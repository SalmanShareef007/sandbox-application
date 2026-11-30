
@description('Azure region for resource deployment')
param location string

@description('Container Apps environment name')
param envName string

@description('Worker Container App name')
param workerAppName string

@description('ACR server URL')
param acrServer string

@description('ACR username for authentication')
param acrUsername string

@description('Full worker image reference')
param workerImageUrl string

@description('Key Vault URI')
param keyVaultUri string

@description('Worker managed identity resource ID')
param workerIdentityId string

@description('Service principal client ID used by Terraform and the Azure SDK')
param armClientId string

@description('Service principal tenant ID')
param armTenantId string

@description('Application environment')
param appEnv string

@description('Microsoft Entra tenant ID')
param entraTenantId string

@description('Microsoft Entra application client ID')
param entraClientId string

@description('Microsoft Entra API audience')
param entraApiAudience string

@description('JSON list of allowed browser origins')
param corsOrigins string

@description('Base URL of the web app, used in emails and alerts')
param frontendBaseUrl string

@description('Azure subscription ID that sandboxes are created in')
param azureSubscriptionId string

@description('Whether an Application Insights connection string was stored in Key Vault')
param hasAppInsights bool = false

@description('Terraform enabled')
param terraformEnabled bool

@description('Terraform environment suffix')
param environmentSuffix string

@description('Subscription that holds the Terraform state storage account')
param terraformStateSubscriptionId string

@description('Terraform state resource group')
param terraformStateResourceGroup string

@description('Terraform state storage account')
param terraformStateStorageAccount string

@description('Terraform state container')
param terraformStateContainer string = 'tfstate'

@description('Terraform state key')
param terraformStateKey string = 'dev.tfstate'

@description('Resource tags')
param tags object = {}

var databaseUrlSecretName = 'database-url'
var acrPasswordSecretName = 'acr-password'
var appInsightsSecretName = 'app-insights-connection-string'

var baseSecrets = [
  {
    name: acrPasswordSecretName
    keyVaultUrl: '${keyVaultUri}secrets/acr-token-password'
    identity: workerIdentityId
  }
  {
    name: databaseUrlSecretName
    keyVaultUrl: '${keyVaultUri}secrets/database-url'
    identity: workerIdentityId
  }
]

var appInsightsSecrets = hasAppInsights ? [
  {
    name: appInsightsSecretName
    keyVaultUrl: '${keyVaultUri}secrets/app-insights-connection-string'
    identity: workerIdentityId
  }
] : []

var baseEnv = [
  { name: 'APP_ENV', value: appEnv }
  { name: 'DATABASE_URL', secretRef: databaseUrlSecretName }
  { name: 'ENTRA_TENANT_ID', value: entraTenantId }
  { name: 'ENTRA_CLIENT_ID', value: entraClientId }
  { name: 'ENTRA_API_AUDIENCE', value: entraApiAudience }
  { name: 'ENTRA_ALLOWED_CLIENT_IDS', value: '["${entraClientId}"]' }
  { name: 'CORS_ORIGINS', value: corsOrigins }
  { name: 'FRONTEND_BASE_URL', value: frontendBaseUrl }
  { name: 'ALLOWED_SANDBOX_ROLES', value: '["Contributor","Owner"]' }
  { name: 'ALLOW_OWNER_ROLE_REQUESTS', value: 'true' }
  // Terraform and the Azure SDK authenticate as the worker's user-assigned managed identity.
  { name: 'ARM_CLIENT_ID', value: armClientId }
  { name: 'ARM_CLIENT_SECRET', secretRef: 'arm-client-secret' }
  { name: 'ARM_TENANT_ID', value: armTenantId }
  { name: 'AZURE_SUBSCRIPTION_ID', value: azureSubscriptionId }
  { name: 'TERRAFORM_ENABLED', value: string(terraformEnabled) }
  { name: 'TERRAFORM_ENVIRONMENT', value: environmentSuffix }
  { name: 'TERRAFORM_STATE_SUBSCRIPTION_ID', value: terraformStateSubscriptionId }
  { name: 'TERRAFORM_STATE_RESOURCE_GROUP', value: terraformStateResourceGroup }
  { name: 'TERRAFORM_STATE_STORAGE_ACCOUNT', value: terraformStateStorageAccount }
  { name: 'TERRAFORM_STATE_CONTAINER', value: terraformStateContainer }
  { name: 'TERRAFORM_STATE_KEY', value: terraformStateKey }
]

var appInsightsEnv = hasAppInsights ? [
  { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', secretRef: appInsightsSecretName }
] : []

// Deploy Log Analytics workspace
resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-${uniqueString(resourceGroup().id)}'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

// Deploy Container Apps environment
resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2023-11-02-preview' = {
  name: envName
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalyticsWorkspace.properties.customerId
        sharedKey: logAnalyticsWorkspace.listKeys().primarySharedKey
      }
    }
    zoneRedundant: false
  }
}

// Deploy background worker
resource workerContainerApp 'Microsoft.App/containerApps@2024-03-01' = {
  name: workerAppName
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${workerIdentityId}': {}
    }
  }
  properties: {
    managedEnvironmentId: containerAppsEnvironment.id
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [
        {
          server: acrServer
          username: acrUsername
          passwordSecretRef: acrPasswordSecretName
        }
      ]
      secrets: concat(baseSecrets, [
        {
          name: 'arm-client-secret'
          keyVaultUrl: '${keyVaultUri}secrets/arm-client-secret'
          identity: workerIdentityId
        }
      ], appInsightsSecrets)
    }
    template: {
      containers: [
        {
          image: workerImageUrl
          name: 'worker'
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
          env: concat(baseEnv, appInsightsEnv)
        }
      ]
      // Jobs are serialised by a database lock, so extra replicas would only sit idle.
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

// Outputs
output environmentId string = containerAppsEnvironment.id
output environmentName string = containerAppsEnvironment.name
output logAnalyticsWorkspaceId string = logAnalyticsWorkspace.id
output logAnalyticsCustomerId string = logAnalyticsWorkspace.properties.customerId
output workerContainerAppId string = workerContainerApp.id
output workerContainerAppName string = workerContainerApp.name
