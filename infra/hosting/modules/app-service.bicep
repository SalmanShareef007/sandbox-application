
@description('Azure region for resource deployment')
param location string

@description('App Service Plan name')
param planName string

@description('API App Service name')
param apiAppServiceName string

@description('UI App Service name')
param uiAppServiceName string

@description('API Docker image URL from source ACR')
param apiImageUrl string

@description('UI Docker image URL from source ACR')
param uiImageUrl string

@description('ACR registry URL')
param acrUrl string

@description('ACR token username')
param acrUsername string

@description('Key Vault URI')
param keyVaultUri string

@description('API User-Assigned Managed Identity resource ID')
param apiIdentityId string

@description('Service principal client ID used by the Azure SDK')
param armClientId string

@description('Service principal tenant ID')
param armTenantId string

@description('UI User-Assigned Managed Identity resource ID')
param uiIdentityId string

@description('Application environment')
param appEnv string

@description('Environment suffix used by Terraform')
param environmentSuffix string

@description('Microsoft Entra tenant ID')
param entraTenantId string

@description('Microsoft Entra application client ID')
param entraClientId string

@description('Microsoft Entra API audience')
param entraApiAudience string

@description('Azure subscription ID')
param azureSubscriptionId string

@description('Whether an Application Insights connection string was stored in Key Vault')
param hasAppInsights bool = false

@description('Customer name shown in the UI navbar')
param customerName string = ''

@description('Enable Terraform operations')
param terraformEnabled bool

@description('Subscription that holds the Terraform state storage account')
param terraformStateSubscriptionId string

@description('Terraform state resource group')
param terraformStateResourceGroup string

@description('Terraform state storage account')
param terraformStateStorageAccount string

@description('Terraform state container')
param terraformStateContainer string

@description('Terraform state key')
param terraformStateKey string

@description('Resource tags')
param tags object = {}

var uiHostname = '${uiAppServiceName}.azurewebsites.net'

var databaseUrlSecretReference = '@Microsoft.KeyVault(SecretUri=${keyVaultUri}secrets/database-url/)'
var acrPasswordSecretReference = '@Microsoft.KeyVault(SecretUri=${keyVaultUri}secrets/acr-token-password/)'
var appInsightsSettings = hasAppInsights ? [
  {
    name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
    value: '@Microsoft.KeyVault(SecretUri=${keyVaultUri}secrets/app-insights-connection-string/)'
  }
] : []

var apiSettings = [
  { name: 'DOCKER_REGISTRY_SERVER_URL', value: 'https://${acrUrl}' }
  // Re-pull the latest image automatically when it is pushed (webhook URL is shown in the portal).
  { name: 'DOCKER_ENABLE_CI', value: 'true' }
  { name: 'DOCKER_REGISTRY_SERVER_USERNAME', value: acrUsername }
  { name: 'DOCKER_REGISTRY_SERVER_PASSWORD', value: acrPasswordSecretReference }
  { name: 'WEBSITES_ENABLE_APP_SERVICE_STORAGE', value: 'false' }
  { name: 'WEBSITES_PORT', value: '8000' }
  { name: 'DATABASE_URL', value: databaseUrlSecretReference }
  { name: 'ALLOW_OWNER_ROLE_REQUESTS', value: 'true' }
  { name: 'ALLOWED_SANDBOX_ROLES', value: '["Contributor","Owner"]' }
  { name: 'APP_ENV', value: appEnv }
  // The API only calls Azure through the SDK (costs, subscriptions); Terraform runs in the worker.
  { name: 'ARM_CLIENT_ID', value: armClientId }
  { name: 'ARM_CLIENT_SECRET', value: '@Microsoft.KeyVault(SecretUri=${keyVaultUri}secrets/arm-client-secret/)' }
  { name: 'ARM_TENANT_ID', value: armTenantId }
  { name: 'AZURE_SUBSCRIPTION_ID', value: azureSubscriptionId }
  { name: 'CORS_ORIGINS', value: '["https://${uiHostname}"]' }
  { name: 'FRONTEND_BASE_URL', value: 'https://${uiHostname}' }
  { name: 'DEBUG', value: 'false' }
  { name: 'ENTRA_ALLOWED_CLIENT_IDS', value: '["${entraClientId}"]' }
  { name: 'ENTRA_API_AUDIENCE', value: entraApiAudience }
  { name: 'ENTRA_CLIENT_ID', value: entraClientId }
  { name: 'ENTRA_REQUIRED_SCOPE', value: 'access_as_user' }
  { name: 'ENTRA_TENANT_ID', value: entraTenantId }
  { name: 'TERRAFORM_ENABLED', value: string(terraformEnabled) }
  { name: 'TERRAFORM_ENVIRONMENT', value: environmentSuffix }
  { name: 'TERRAFORM_STATE_SUBSCRIPTION_ID', value: terraformStateSubscriptionId }
  { name: 'TERRAFORM_STATE_CONTAINER', value: terraformStateContainer }
  { name: 'TERRAFORM_STATE_KEY', value: terraformStateKey }
  { name: 'TERRAFORM_STATE_RESOURCE_GROUP', value: terraformStateResourceGroup }
  { name: 'TERRAFORM_STATE_STORAGE_ACCOUNT', value: terraformStateStorageAccount }
  { name: 'WEBSITE_HTTPLOGGING_RETENTION_DAYS', value: '3' }
]

// Shared Linux App Service Plan
resource appServicePlan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: planName
  location: location
  tags: tags
  sku: {
    name: 'B1'
    tier: 'Basic'
    capacity: 1
  }
  kind: 'linux'
  properties: {
    reserved: true
  }
}

// API App Service
resource apiAppService 'Microsoft.Web/sites@2023-01-01' = {
  name: apiAppServiceName
  location: location
  tags: tags
  kind: 'app,linux'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${apiIdentityId}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    keyVaultReferenceIdentity: apiIdentityId
    siteConfig: {
      linuxFxVersion: 'DOCKER|${apiImageUrl}'
      minTlsVersion: '1.2'
      http20Enabled: true
      numberOfWorkers: 1
      alwaysOn: true
      healthCheckPath: '/api/v1/health'
      appSettings: concat(apiSettings, appInsightsSettings)
    }
  }
}

// UI App Service
resource uiAppService 'Microsoft.Web/sites@2023-01-01' = {
  name: uiAppServiceName
  location: location
  tags: tags
  kind: 'app,linux'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uiIdentityId}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    keyVaultReferenceIdentity: uiIdentityId
    siteConfig: {
      linuxFxVersion: 'DOCKER|${uiImageUrl}'
      minTlsVersion: '1.2'
      http20Enabled: true
      numberOfWorkers: 1
      appSettings: [
        {
          name: 'DOCKER_REGISTRY_SERVER_URL'
          value: 'https://${acrUrl}'
        }
        {
          name: 'DOCKER_REGISTRY_SERVER_USERNAME'
          value: acrUsername
        }
        {
          name: 'DOCKER_REGISTRY_SERVER_PASSWORD'
          value: acrPasswordSecretReference
        }
        {
          name: 'WEBSITES_ENABLE_APP_SERVICE_STORAGE'
          value: 'false'
        }
        {
          name: 'WEBSITES_PORT'
          value: '3000'
        }
        {
          name: 'NODE_ENV'
          value: 'production'
        }
        {
          name: 'NEXT_PUBLIC_API_SCOPE'
          value: 'api://${entraApiAudience}/access_as_user'
        }
        {
          name: 'NEXT_PUBLIC_CUSTOMER_NAME'
          value: toUpper(customerName)
        }
        {
          name: 'NEXT_PUBLIC_API_BASE_URL'
          value: 'https://${apiAppServiceName}.azurewebsites.net'
        }
        {
          name: 'NEXT_PUBLIC_CLIENT_ID'
          value: entraClientId
        }
        {
          name: 'NEXT_PUBLIC_REDIRECT_URI'
          value: 'https://${uiHostname}/login'
        }
        {
          name: 'NEXT_PUBLIC_TENANT_ID'
          value: entraTenantId
        }
      ]
    }
  }
}

// Outputs
output appServicePlanId string = appServicePlan.id
output appServicePlanName string = appServicePlan.name

output apiAppServiceId string = apiAppService.id
output apiAppServiceName string = apiAppService.name
output apiAppServiceHostname string = apiAppService.properties.defaultHostName

output uiAppServiceId string = uiAppService.id
output uiAppServiceName string = uiAppService.name
output uiAppServiceHostname string = uiAppService.properties.defaultHostName

output apiIdentityResourceId string = apiIdentityId
output uiIdentityResourceId string = uiIdentityId
