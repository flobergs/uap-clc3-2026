targetScope = 'subscription'

param name string
param location string   // mit location meint ms azure die region in der die resource group erstellt werden soll, z.b. westeurope, northeurope, eastus, usw.
param tags object

// rg ... name der bicep resource, kann beliebig gewählt werden, ist aber in diesem fall sinnvollerweise "rg" (resource group) genannt
// rg.name ... name der azure resource group, die erstellt werden soll
resource rg 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: name
  location: location
  tags: tags
}

output id string = rg.id
output name string = rg.name
