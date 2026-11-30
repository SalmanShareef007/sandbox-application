@description('Azure region for resource deployment')
param location string

@description('Key Vault name')
param vaultName string

@description('Resource tags')
param tags object = {}

@description('API managed identity principal (object) ID')
param apiIdentityPrincipalId string

@description('UI managed identity principal (object) ID')
param uiIdentityPrincipalId string

@description('Worker managed identity principal (object) ID')
param workerIdentityPrincipalId string

// Purge protection cannot be turned off once enabled, and a soft-deleted vault of the same name
// blocks a redeploy until its retention period ends.
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enablePurgeProtection: true
    publicNetworkAccess: 'Enabled'
    accessPolicies: [
      for principalId in [
        apiIdentityPrincipalId
        uiIdentityPrincipalId
        workerIdentityPrincipalId
      ]: {
        tenantId: subscription().tenantId
        objectId: principalId
        permissions: {
          secrets: [
            'get'
          ]
        }
      }
    ]
  }
}

output id string = keyVault.id
output name string = keyVault.name
output vaultUri string = keyVault.properties.vaultUri
