
targetScope = 'resourceGroup'

@description('Azure region for resource deployment')
param location string = resourceGroup().location

@description('Environment name suffix, such as dev or prod')
param suffix string

@description('Image tag for container deployments')
param imageTag string = 'latest'

@description('Customer name. Images are pulled from <customer>/sandbox-*; leave empty to use the unprefixed images.')
param customer string = ''

@description('Database administrator username')
param dbAdminUser string = 'sandboxadmin'

@description('Database administrator password. Generated per deployment; the app reads it from Key Vault.')
@secure()
param dbAdminPassword string = '${newGuid()}${toUpper(uniqueString(newGuid()))}a1!'

@description('Source ACR registry URL')
param sourceAcrUrl string = 'acrsbxdev7e76e808.azurecr.io'

@description('ACR repository token username')
param acrTokenUsername string

@description('ACR repository token password')
@secure()
param acrTokenPassword string

// Application configuration
@description('Application environment')
param appEnv string = 'production'

@description('Entra Tenant ID')
param entraTenantId string

@description('Entra Client ID')
param entraClientId string

@description('Entra API Audience')
param entraApiAudience string

@description('Subscription where Terraform creates sandboxes. Defaults to the deployment subscription.')
param azureSubscriptionId string = subscription().subscriptionId

@description('Service principal client ID used by Terraform and the Azure SDK')
param armClientId string

@description('Service principal client secret')
@secure()
param armClientSecret string

@description('Service principal tenant ID')
param armTenantId string

@description('Service principal object ID, used to grant it access to the state storage. Leave empty to assign it manually.')
param armPrincipalId string = ''

@description('Terraform enabled')
param terraformEnabled bool = true

@description('Terraform state key')
param terraformStateKey string = 'dev.tfstate'

@description('Application Insights connection string')
@secure()
param appInsightsConnString string = ''

@description('PostgreSQL database name')
param dbName string = 'sandboxDB'

// 0.0.0.0-0.0.0.0 is the Azure-services rule: it lets every Azure resource (in any tenant) reach the server,
// which is needed while the API and worker have no fixed outbound IPs. Replace it with the approved egress IPs
// (or private networking) for stricter environments.
@description('PostgreSQL firewall rules')
param postgresFirewallRules array = [
  {
    name: 'AllowAzureServices'
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
]

// Resource tags
var tags = {
  Application: 'sandbox'
  Environment: suffix
  ManagedBy: 'Bicep'
}

// Resource naming
var resourceSuffix = uniqueString(resourceGroup().id, suffix)

var storageAccountName = 'stgsbx${resourceSuffix}'

// Terraform state lives in the storage account this template deploys (container 'tfstate').
var terraformStateSubscriptionId = subscription().subscriptionId
var terraformStateResourceGroup = resourceGroup().name
var terraformStateStorageAccount = storageAccountName
var terraformStateContainer = 'tfstate'
var postgresServerName = 'psql-sbx-${resourceSuffix}'
var containerAppsEnvName = 'cae-sbx-${resourceSuffix}'
var workerAppName = 'app-sbx-worker-${resourceSuffix}'
var appServicePlanName = 'asp-sbx-${resourceSuffix}'
var apiAppServiceName = 'app-sbx-api-${resourceSuffix}'
var uiAppServiceName = 'app-sbx-ui-${resourceSuffix}'
var keyVaultName = 'kv-sbx-${resourceSuffix}'

var postgresDatabaseName = dbName

// Hostnames are deterministic, so the API, worker and UI can reference each other without a circular dependency.
var uiHostname = '${uiAppServiceName}.azurewebsites.net'
var uiBaseUrl = 'https://${uiHostname}'

// Container image references
var imagePrefix = empty(customer) ? '' : '${toLower(customer)}/'
var apiImageUrl = '${sourceAcrUrl}/${imagePrefix}sandbox-api:${imageTag}'
var uiImageUrl = '${sourceAcrUrl}/${imagePrefix}sandbox-ui:${imageTag}'

// 1. Managed identities

module apiIdentity './modules/managed-identity.bicep' = {
  name: 'api-identity-${resourceSuffix}'
  params: {
    location: location
    name: 'id-api-sbx-${resourceSuffix}'
    tags: tags
  }
}

module uiIdentity './modules/managed-identity.bicep' = {
  name: 'ui-identity-${resourceSuffix}'
  params: {
    location: location
    name: 'id-ui-sbx-${resourceSuffix}'
    tags: tags
  }
}

module workerIdentity './modules/managed-identity.bicep' = {
  name: 'worker-identity-${resourceSuffix}'
  params: {
    location: location
    name: 'id-worker-sbx-${resourceSuffix}'
    tags: tags
  }
}

// 2. Storage account

module storageAccount './modules/storage.bicep' = {
  name: 'storage-${resourceSuffix}'
  params: {
    location: location
    name: storageAccountName
    tags: tags
  }
}

// 3. Key Vault

module keyVault './modules/key-vault.bicep' = {
  name: 'keyvault-${resourceSuffix}'
  params: {
    location: location
    vaultName: keyVaultName
    tags: tags
    apiIdentityPrincipalId: apiIdentity.outputs.principalId
    uiIdentityPrincipalId: uiIdentity.outputs.principalId
    workerIdentityPrincipalId: workerIdentity.outputs.principalId
  }
}

// 4. PostgreSQL

module postgresDatabase './modules/postgresql.bicep' = {
  name: 'postgres-${resourceSuffix}'
  params: {
    location: location
    serverName: postgresServerName
    databaseName: postgresDatabaseName
    adminUsername: dbAdminUser
    adminPassword: dbAdminPassword
    firewallRules: postgresFirewallRules
    tags: tags
  }
}

// 5. Key Vault secrets

module keyVaultSecrets './modules/key-vault-secrets.bicep' = {
  name: 'keyvault-secrets-${resourceSuffix}'
  params: {
    vaultName: keyVaultName
    dbAdminUsername: dbAdminUser
    dbAdminPassword: dbAdminPassword
    dbHost: postgresDatabase.outputs.serverFqdn
    dbName: postgresDatabaseName
    armClientSecret: armClientSecret
    acrTokenUsername: acrTokenUsername
    acrTokenPassword: acrTokenPassword
    appInsightsConnString: appInsightsConnString
  }
  dependsOn: [
    keyVault
  ]
}

// 6. Terraform state storage permission (worker identity, by principal object ID)

module roleAssignments './modules/role-assignments.bicep' = if (terraformEnabled && !empty(armPrincipalId)) {
  name: 'terraform-storage-role-${resourceSuffix}'
  params: {
    storageAccountName: storageAccount.outputs.name
    terraformPrincipalId: armPrincipalId
  }
}

// 7. API and UI App Services

module appService './modules/app-service.bicep' = {
  name: 'appservice-${resourceSuffix}'
  params: {
    location: location
    planName: appServicePlanName
    apiAppServiceName: apiAppServiceName
    uiAppServiceName: uiAppServiceName
    apiImageUrl: apiImageUrl
    uiImageUrl: uiImageUrl
    acrUrl: sourceAcrUrl
    acrUsername: acrTokenUsername
    keyVaultUri: keyVault.outputs.vaultUri
    apiIdentityId: apiIdentity.outputs.id
    armClientId: armClientId
    armTenantId: armTenantId
    uiIdentityId: uiIdentity.outputs.id
    appEnv: appEnv
    environmentSuffix: suffix
    entraTenantId: entraTenantId
    entraClientId: entraClientId
    entraApiAudience: entraApiAudience
    azureSubscriptionId: azureSubscriptionId
    hasAppInsights: !empty(appInsightsConnString)
    terraformEnabled: terraformEnabled
    terraformStateSubscriptionId: terraformStateSubscriptionId
    terraformStateResourceGroup: terraformStateResourceGroup
    terraformStateStorageAccount: terraformStateStorageAccount
    terraformStateContainer: terraformStateContainer
    terraformStateKey: terraformStateKey
    tags: tags
  }
  dependsOn: [
    keyVaultSecrets
  ]
}

// 8. Worker Container App

module containerAppsEnvironment './modules/container-apps.bicep' = {
  name: 'container-apps-${resourceSuffix}'
  params: {
    location: location
    envName: containerAppsEnvName
    workerAppName: workerAppName
    acrServer: sourceAcrUrl
    acrUsername: acrTokenUsername
    workerImageUrl: '${sourceAcrUrl}/${imagePrefix}sandbox-worker:${imageTag}'
    keyVaultUri: keyVault.outputs.vaultUri
    workerIdentityId: workerIdentity.outputs.id
    armClientId: armClientId
    armTenantId: armTenantId
    appEnv: appEnv
    entraTenantId: entraTenantId
    entraClientId: entraClientId
    entraApiAudience: entraApiAudience
    corsOrigins: '["${uiBaseUrl}"]'
    frontendBaseUrl: uiBaseUrl
    azureSubscriptionId: azureSubscriptionId
    hasAppInsights: !empty(appInsightsConnString)
    terraformEnabled: terraformEnabled
    environmentSuffix: suffix
    terraformStateSubscriptionId: terraformStateSubscriptionId
    terraformStateResourceGroup: terraformStateResourceGroup
    terraformStateStorageAccount: terraformStateStorageAccount
    terraformStateContainer: terraformStateContainer
    terraformStateKey: terraformStateKey
    tags: tags
  }
  dependsOn: [
    keyVaultSecrets
  ]
}

// Outputs

output apiAppServiceUrl string = appService.outputs.apiAppServiceHostname
output uiAppServiceUrl string = appService.outputs.uiAppServiceHostname
output entraRedirectUri string = '${uiBaseUrl}/login'
output keyVaultUri string = keyVault.outputs.vaultUri
output postgresServerFqdn string = postgresDatabase.outputs.serverFqdn
output postgresDatabaseName string = postgresDatabase.outputs.databaseName
output storageAccountName string = storageAccount.outputs.name
output containerAppsEnvironmentId string = containerAppsEnvironment.outputs.environmentId
output workerContainerAppId string = containerAppsEnvironment.outputs.workerContainerAppId
output apiIdentityPrincipalId string = apiIdentity.outputs.principalId
output uiIdentityPrincipalId string = uiIdentity.outputs.principalId
output workerIdentityPrincipalId string = workerIdentity.outputs.principalId
