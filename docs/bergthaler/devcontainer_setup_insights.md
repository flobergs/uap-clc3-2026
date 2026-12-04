# Devcontainer-Setup: Erkenntnisse

Interpretation von [devcontainer_setup.log](devcontainer_setup.log). Das Log wurde am 2026-12-04 im
laufenden Container erstellt (Windows-Host, WSL2, Docker Desktop, VS Code Dev Containers).

> Was das Log abdeckt: den Zustand nach dem Setup (Tool-Versionen, Lifecycle-Marker,
> VS-Code-Server-Logs). Was es nicht abdeckt: den Docker-Build-Output selbst. Dieser liegt nur auf
> dem Host (VS Code → *Dev Containers: Show Container Log*) und kann bei Bedarf als
> `devcontainer_build.log` hier ergänzt werden.

## Ergebnis

Das Setup hat funktioniert. Image-Build, Features und `postCreateCommand` liefen durch, und alle
Werkzeuge aus dem README sind vorhanden.

| Werkzeug | Version | Quelle |
|---|---|---|
| Python | 3.13.18 | Base-Image `devcontainers/python:3.13-bookworm` |
| Azure CLI | 2.94.0 | Dockerfile (`InstallAzureCLIDeb`) |
| Bicep CLI | 0.49.2 | Dockerfile (`az bicep install`) |
| Azure Functions Core Tools | 4.17.0 | Dockerfile (GitHub-Release-Zip, SHA-256-geprüft) |
| GitHub CLI | 2.106.1 | Dockerfile (apt-Repo cli.github.com) |
| jq | 1.6 | Dockerfile (Debian) |
| Docker CLI / Compose | 29.10.1 / v5.8.1 | Feature `docker-outside-of-docker` 1.10.3 |
| Claude Code | 2.1.197 | Feature `anthropics/claude-code` 1.0.5 (lokal ergänzt) |
| Node / npm | 18.20.8 / 10.8.2 | wird vom Claude-Code-Feature mitinstalliert |

Zeitlicher Ablauf (Lifecycle-Marker und Log-Zeitstempel, UTC):

- 11:42:46: `onCreate`, `updateContent` und `postCreate` sind abgeschlossen.
- 11:42:52: Der VS-Code-Server startet.
- 11:46–11:47: Die Extensions sind aktiv. Bicep braucht 25 s, weil es beim ersten Start eine
  .NET-Runtime herunterlädt.

## Beobachtungen

### 1. `postCreateCommand` hat die Python-Abhängigkeiten installiert, verschluckt aber Fehler
`pip list --user` zeigt das vollständige Set aus `requirements-dev.txt`: `azure-functions`,
`azure-ai-projects`, `azure-storage-blob`, `azure-identity`, `openai`, `pytest` und weitere.
Der Befehl endet jedoch mit `2>/dev/null || true`. Ein fehlgeschlagener `pip install` würde den
Container-Start also nicht abbrechen und keine Meldung hinterlassen. Ein fehlendes Paket fällt dann
erst bei `pytest` oder `func start` auf.
→ Bei Problemen mit Imports zuerst `python3 -m pip list --user` prüfen. Optional kann man
`|| true` durch eine sichtbare Warnung ersetzen.

### 2. Git meldet „dubious ownership“ (relevant)
Die Workspace-Dateien gehören `vscode` (über den Windows-Bind-Mount), der Container läuft aber als
`root` (`remoteUser: root`). Git lehnt das Repo deshalb ab. Laut `Git.log` erkennt die Source-Control-Ansicht
von VS Code das Repository nicht, und auch `git status` auf der Shell schlägt fehl.
→ Abhilfe (einmalig im Container):
```bash
git config --global --add safe.directory /workspaces/uap-clc3-2026
```
Dauerhaft lässt sich das als zusätzlicher Schritt im `postCreateCommand` lösen.

### 3. docker-outside-of-docker funktioniert
`docker ps` aus dem Container zeigt den Devcontainer selbst (`vsc-uap-clc3-2026-…`). Der
Host-Docker-Socket ist also korrekt durchgereicht. Gestartete Container laufen jedoch als
*Geschwister* auf dem Host und nicht im Devcontainer. Für Bind-Mounts bei `docker run -v` gelten
deshalb Host-Pfade, nicht `/workspaces/...`.

### 4. Lokale Änderung: Claude-Code-Feature
`devcontainer.json` und `devcontainer-lock.json` sind gegenüber dem Upstream-Stand geändert: Das
Feature `ghcr.io/anthropics/devcontainer-features/claude-code:1.0` ist hinzugekommen und per Digest
gepinnt. Es bringt Node 18 mit. Das ist eine persönliche Ergänzung und für das Projekt nicht nötig.
Vor einem PR an das Kursrepo sollte man entscheiden, ob sie mitgehen soll.

### 5. Artefakt `NUL` im Repo-Root
Im Root liegt eine Datei `NUL`, die eine Zeile aus `known_hosts` enthält (`[localhost]:56952 ssh-ed25519 …`).
Sie entsteht typischerweise, wenn ein Windows-Befehl nach `> NUL` umleitet und die Umleitung in
einem Linux- oder Git-Bash-Kontext ausgeführt wird. Dort ist `NUL` kein Gerät, sondern ein normaler Dateiname.
Wahrscheinlich stammt die Datei aus dem SSH-/Agent-Forwarding beim Container-Start.
→ Nicht committen. Löschen oder in `.gitignore` aufnehmen. Unter Windows lässt sich die Datei nur
schwer löschen, im Container geht es einfach mit `rm NUL`.

### 6. Kleinere Warnungen ohne Handlungsbedarf
- `dotnet-install: Failed to get the version using productVersion.txt`: Der Installer weicht auf
  den Download-Link aus, und die Runtime wurde erfolgreich installiert. Der Bicep-Language-Server
  läuft.
- `DiagnosticCollection with name 'Pylance' does already exist`: Pylance wurde doppelt
  registriert. Diese Warnung ist harmlos.
- `jq 1.6` (Debian bookworm) ist älter als die aktuelle Version 1.7. Für die Skripte reicht 1.6.

### 7. Dockerfile-Entscheidungen, die sich bewährt haben
- Core Tools kommen aus dem GitHub-Release mit SHA-256-Prüfung statt über den toten Kurzlink
  `aka.ms/InstallAzureFuncCoreTools`, der früher den Build gebrochen hat.
- Die Architektur wird per `dpkg --print-architecture` erkannt, damit das Image auf x64 und arm64
  (Apple Silicon) baut.
- Ein Nachteil bleibt: `releases/latest` ist nicht gepinnt. Zwei Builds an verschiedenen Tagen
  können daher unterschiedliche `func`-Versionen enthalten. Außerdem kann die nicht authentifizierte
  GitHub-API in das Rate-Limit laufen (60 Requests/h).

### 8. DNS: Das WSL-AAAA-Problem aus Lab 4 tritt auch hier auf

Der Container löst Namen über den WSL-DNS-Proxy `10.255.255.254` auf (DNS-Tunneling). Wie in
Lab 4 bleiben dort AAAA-Anfragen hängen, und zwar gezielt für Namen **ohne** IPv6-Eintrag. Diese
Antworten ohne Daten (NODATA) kommen gar nicht oder erst nach rund 3,5 s an. A-Anfragen und
AAAA-Anfragen für Namen mit IPv6-Eintrag sind schnell.

| Ziel | AAAA via WSL-Proxy | Betroffen |
|---|---|---|
| `github.com`, `api.github.com` | Timeout / 3,5 s | `gh`, `git push/pull`, Core-Tools-Download im Dockerfile |
| `ghcr.io` | Timeout / 3,5 s | Devcontainer-Features (Claude Code, docker-outside-of-docker) |
| `aka.ms` | Timeout / 3,5 s | Azure-CLI-Installer im Dockerfile |
| `management.azure.com`, `login.microsoftonline.com` | ~50 ms | **nicht** betroffen (`az`, Bicep-Deployments) |
| `files.pythonhosted.org` | ~60 ms | **nicht** betroffen (`pip`) |

Gemessene Folgen:

- `curl https://github.com` braucht ~11 s, mit `-4` dagegen ~0,3 s.
- `getent ahosts github.com` braucht 11,5 s, `getent ahostsv4` dagegen 60 ms.
- Python (`urllib` auf `api.github.com`) braucht ~12 s.
- Container über docker-outside-of-docker erben denselben Nameserver; `nslookup github.com` dauert
  dort ~5 s.

Unterschied zu Lab 4: In diesem Setup gibt es kein Podman bzw. minikube und kein aardvark-dns.
Deshalb fallen die Probleme 1 (stale Boot-ID) und 4 (`firewall_driver`) weg, und der Lab-4-Fix
`podman network update --dns-add` ist hier nicht anwendbar. Die Aufrufe scheitern auch nicht,
denn die Timeouts der Tools sind länger als die DNS-Verzögerung. Sie werden aber pro Verbindung
um ~10 s langsamer. Kritisch wird das bei kurzen Timeouts, etwa `curl --max-time 10` oder den
GitHub-API-Abfragen in `scripts/preflight.sh`.

Mögliche Lösungen, vom besten zum schwächsten:
1. **Windows-seitig (behebt die Ursache):** In `%UserProfile%\.wslconfig` unter `[wsl2]`
   `dnsTunneling=false` setzen, danach `wsl --shutdown` und den Container neu öffnen. Das wirkt
   für alle WSL- und Docker-Umgebungen, muss aber von jeder Person lokal gemacht werden.
2. **Pro Container:** in `devcontainer.json` `"runArgs": ["--dns=1.1.1.1", "--dns=8.8.8.8"]`
   setzen. Das wirkt nur im Devcontainer und nicht in Netzen, die öffentliche DNS-Server sperren
   (eventuell im FH-Netz). Daher nicht ins gemeinsame Repo übernehmen.
3. **Workaround:** IPv4 bevorzugen, z. B. per `curl -4`. Ein Eintrag in `/etc/gai.conf` hilft
   nicht, weil glibc trotzdem A und AAAA parallel abfragt.

**Angewendet am 2026-12-04 (nur im laufenden Container):** `/etc/resolv.conf` zeigt jetzt auf
`1.1.1.1`, `8.8.8.8` und, als Fallback für Netze mit gesperrtem öffentlichem DNS, auf
`10.255.255.254` (`options timeout:2 attempts:2`). Das Ergebnis: `curl https://github.com` braucht
~0,3 s statt ~11 s, `getent ahosts github.com` 65 ms statt 11,5 s.

Einschränkungen:
- Docker erzeugt die Datei bei jedem Container-Start neu. Nach einem Restart oder Rebuild ist der
  Fix also weg. Zurück zum Original: `cp /root/resolv.conf.wsl-orig /etc/resolv.conf`.
- Container, die per docker-outside-of-docker gestartet werden, nutzen weiterhin den WSL-Proxy.
- Dauerhaft wirkt nur die Windows-seitige Lösung (`dnsTunneling=false`) oder `runArgs` mit `--dns`.

**Dauerhaft behoben am 2026-12-04 (Windows-seitig):** In `%UserProfile%\.wslconfig` steht unter
`[wsl2]` jetzt `dnsTunneling=false`. Danach folgten `wsl --shutdown`, ein Neustart von Podman und
ein Reconnect des Devcontainers. Der Container-Restart hat den Zwischen-Fix in `/etc/resolv.conf`
wie erwartet überschrieben. Die Datei verweist nun auf die echten Nameserver des Netzes
(`192.168.178.1` = FRITZ!Box, `10.196.96.49`), nicht mehr auf den WSL-Proxy. Gemessen:

| | vor dem Fix | nach dem Fix |
|---|---|---|
| AAAA `github.com` (direkt) | Timeout / 3,5 s | 3–50 ms |
| `getent ahosts github.com` | 11,5 s | 72 ms |
| `curl https://github.com` | ~11 s | ~0,33 s |
| Python → `api.github.com` | 11,9 s | 0,42 s |
| `nslookup` in `docker run`-Container | ~5 s | 0,05 s |

Damit sind auch Container behoben, die per docker-outside-of-docker gestartet werden. Der
Zwischen-Fix (`runArgs`/`resolv.conf`) ist nicht mehr nötig. Die Einstellung gilt pro Rechner;
alle anderen im Team, die WSL nutzen, müssen sie selbst setzen.

## Umgebung (Referenz)
- Host: Windows mit WSL2-Kernel 6.18.58.1, x86_64, 8 CPUs, 15 GiB RAM
- Container: Debian 12 (bookworm), Benutzer `root`
- Workspace: `/workspaces/uap-clc3-2026` (35 GB von 1 TB belegt)

## Offene To-dos
- [ ] `safe.directory` setzen (siehe Punkt 2), eventuell im `postCreateCommand`
- [ ] `NUL` entfernen bzw. in `.gitignore` aufnehmen
- [ ] Entscheiden, ob das Claude-Code-Feature committet wird
- [x] DNS: `dnsTunneling=false` in `.wslconfig` gesetzt und verifiziert (siehe Punkt 8)
- [ ] Optional: den Host-Build-Log als `devcontainer_build.log` ergänzen
