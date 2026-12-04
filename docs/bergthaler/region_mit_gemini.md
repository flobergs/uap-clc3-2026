# Region- und Modellwahl: polandcentral mit gpt-4.1-mini

Stand: 2026-12-04, Subscription „Azure for Students“ (Tenant FH OOe, Quota-Tier „Free Tier“).

## Ergebnis

| | Upstream-Default | Gewählt |
|---|---|---|
| Region | laut `preflight.sh` | **`polandcentral`** (Ausweichregion: `spaincentral`) |
| Modell | `gpt-5-mini` (2025-08-07) | **`gpt-4.1-mini` (2025-04-14)** |
| SKU | GlobalStandard | GlobalStandard (unverändert) |
| Kontingent | 0 TPM | 200K TPM |

## Problem: gpt-5-mini hat kein Kontingent

`scripts/preflight.sh` (Original) brach mit diesem Ergebnis ab:

```
[INFO] allowed regions (policy): centralindia,denmarkeast,indiasouthcentral,polandcentral,spaincentral
[INFO] candidate regions (allowed ∩ Flex ∩ AI ∩ core services): centralindia polandcentral spaincentral
REGION                 LIMIT(KTPM) USED     REMAINING   STATUS
centralindia           n/a        n/a      n/a         UNAVAILABLE
polandcentral          0          0        0           EXHAUSTED
spaincentral           0          0        0           EXHAUSTED
[FAIL] no candidate region has remaining gpt-5-mini GlobalStandard quota > 0 — DO NOT DEPLOY yet.
```

Die Azure Policy erlaubt nur fünf Regionen. Davon bieten nur drei alle benötigten Dienste an
(Flex Consumption, Foundry, Cosmos DB, Event Grid). In keiner dieser drei hat die Subscription
Kontingent für `gpt-5-mini`.

## Analyse: Welche Modelle haben Kontingent?

Abgefragt mit `az cognitiveservices usage list --location <region>` (OpenAI-Einträge mit Limit > 0)
und `az cognitiveservices model list --location <region>`:

| Modell | GlobalStandard-Kontingent PL / ES | Lifecycle | Retirement | Bewertung |
|---|---|---|---|---|
| gpt-5-mini | 0 / 0 | GA | 2027-07-13 | kein Kontingent |
| gpt-5-nano | 0 / 0 | GA | 2027-02-09 | kein Kontingent |
| **gpt-4.1-mini** | **200K / 200K** | Legacy | **2027-04-14** | ✅ versteht Bilder, verfügbar bis nach Semesterende |
| o4-mini | 100K / 100K | **Deprecated** | 2026-11-19 (bereits vorbei) | ❌ |
| gpt-4o-mini | 0 / 0 | Deprecating | 2027-04-14 | ❌ laut Repo bei neuen Deployments abgelehnt |

`centralindia` hat für kein OpenAI-Modell Kontingent.

**Fallstrick bei der Schreibweise:** Der Kontingent-Eintrag heißt `OpenAI.GlobalStandard.gpt4.1-mini`
(ohne Bindestrich nach „gpt“). Der Modellname für das Deployment ist dagegen `gpt-4.1-mini`. Mit
`MODEL_FAMILY="gpt-4.1-mini"` meldete `preflight.sh` deshalb überall `UNAVAILABLE`.

## Änderungen

### `scripts/preflight.sh`
```bash
#MODEL_FAMILY="gpt-5-mini"          # model we deploy in the Foundry project
MODEL_FAMILY="gpt4.1-mini"          # Schreibweise des Kontingent-Eintrags, NICHT des Modellnamens
```
Ergebnis:
```
REGION                 LIMIT(KTPM) USED     REMAINING   STATUS
centralindia           n/a        n/a      n/a         UNAVAILABLE
polandcentral          200        0        200         OK
spaincentral           200        0        200         OK

RECOMMENDED LOCATION: polandcentral
```

### `infrastructure/main.bicep`
Die drei Werte müssen zusammenpassen:

| Parameter | alt | neu |
|---|---|---|
| `modelName` | `gpt-5-mini` | `gpt-4.1-mini` |
| `modelVersion` | `2025-08-07` | `2025-04-14` (die alte Version gibt es für gpt-4.1-mini nicht, das Deployment würde fehlschlagen) |
| `modelDeploymentName` | `gpt-5-mini` | `gpt-4.1-mini` (nur ein Name, aber sonst irreführend in Logs und Cosmos-Dokumenten) |

Prüfung: `az deployment sub validate --location polandcentral --template-file infrastructure/main.bicep …`
meldete `Succeeded`.

### Funktionscode: keine Änderung nötig
- `function_app.py` liest den Deployment-Namen aus der App-Setting `FOUNDRY_MODEL_DEPLOYMENT`.
  Bicep setzt sie aus `modelDeploymentName`.
- Der Aufruf (Chat Completions mit `image_url`, `max_completion_tokens`, ohne `temperature`)
  funktioniert auch mit gpt-4.1-mini.

## Deployment

Der Deploy-Befehl, den `preflight.sh` ausgibt, kann unverändert bleiben, weil die neuen Defaults
in `main.bicep` stehen. Statt den Default zu ändern, lassen sich die Werte auch explizit übergeben:

```bash
export RG_NAME="rg-clc3-bergthaler"     # preflight schlägt rg-clc3-root vor ($USER = root im Container)
export LOCATION="polandcentral"
export UPLOAD_TOKEN="$(openssl rand -hex 16)"
az deployment sub create --name clc3-2026 --location "$LOCATION" \
  --template-file infrastructure/main.bicep \
  --parameters rgName="$RG_NAME" location="$LOCATION" uploadToken="$UPLOAD_TOKEN" \
               modelName=gpt-4.1-mini modelVersion=2025-04-14 modelDeploymentName=gpt-4.1-mini
```

Wenn `polandcentral` mit einem Kapazitätsfehler scheitert: die Resource Group löschen und das
Deployment mit `spaincentral`, einem neuen `rgName` und einem neuen `--name` (z. B. `clc3-2026-r2`)
wiederholen.

## Offene Punkte
- [ ] Optional für gpt-5-mini eine Kontingent-Erhöhung beantragen (Foundry-Portal → Management
      center → Quota). Bei „Azure for Students“ ist eine Freigabe nicht garantiert.
- [ ] Der LV-Leitung melden, falls andere Studierende dasselbe Problem haben: Upstream-Default ist
      `gpt-5-mini`.
- [ ] `gh auth login` und `preflight.sh` erneut ausführen, damit Step 6 die GitHub-Secrets
      und -Variablen setzt.
- [ ] Vor dem Retirement am 2027-04-14 prüfen, ob gpt-5-mini inzwischen Kontingent hat.
