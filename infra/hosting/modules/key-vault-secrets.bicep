
@description('Name of the existing Key Vault')
param vaultName string

@description('PostgreSQL administrator username')
param dbAdminUsername string

@secure()
@description('PostgreSQL administrator password')
param dbAdminPassword string

@description('PostgreSQL server fully qualified domain name')
param dbHost string

@description('PostgreSQL database name')
param dbName string

@description('Source ACR pull token username')
param acrTokenUsername string

@secure()
@description('Source ACR pull token password')
param acrTokenPassword string

@secure()
@description('Application Insights connection string')
param appInsightsConnString string = ''

@secure()
@description('Service principal client secret used by Terraform and the Azure SDK')
param armClientSecret string

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: vaultName
}

var databaseUrl = 'postgresql://${dbAdminUsername}:${uriComponent(dbAdminPassword)}@${dbHost}:5432/${dbName}?sslmode=require'

resource dbAdminUsernameSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'db-admin-username'
  properties: {
    value: dbAdminUsername
  }
}

resource dbAdminPasswordSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'db-admin-password'
  properties: {
    value: dbAdminPassword
  }
}

resource databaseUrlSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'database-url'
  properties: {
    value: databaseUrl
  }
}

resource acrTokenUsernameSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'acr-token-username'
  properties: {
    value: acrTokenUsername
  }
}

resource acrTokenPasswordSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'acr-token-password'
  properties: {
    value: acrTokenPassword
  }
}

resource armClientSecretStore 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'arm-client-secret'
  properties: {
    value: armClientSecret
  }
}

resource appInsightsSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = if (!empty(appInsightsConnString)) {
  parent: keyVault
  name: 'app-insights-connection-string'
  properties: {
    value: appInsightsConnString
  }
}

output keyVaultId string = keyVault.id
output keyVaultName string = keyVault.name
output databaseUrlSecretName string = databaseUrlSecret.name
output databaseUsernameSecretName string = dbAdminUsernameSecret.name
output dbCredentialSecretReference string = dbAdminPasswordSecret.name
output acrTokenUsernameReference string = acrTokenUsernameSecret.name
output acrCredentialReference string = acrTokenPasswordSecret.name
