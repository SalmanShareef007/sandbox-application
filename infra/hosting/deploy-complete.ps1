
param(
    [string]$ResourceGroup,
    [string]$Location,
    [string]$Suffix,

    # Any value below overrides variables.ps1; variables.ps1 is optional.
    [string]$DeploymentTenantId,
    [string]$SubscriptionId,
    [string]$SandboxSubscriptionId,
    [string]$EntraTenantId,
    [string]$EntraClientId,
    [securestring]$EntraClientSecret,
    [string]$EntraApiAudience,

    [string]$AcrUrl,
    [string]$Customer,
    [string]$AcrUsername,
    [securestring]$AcrPassword,
    [string]$DbAdminUser,
    [securestring]$DbAdminPassword,

    # Tags required by subscription policies on resource groups.
    [string]$CreatedBy = $env:USERNAME,
    [string]$Purpose = "Azure Sandbox Platform",

    [switch]$Deploy,
    [switch]$Force
)

$ErrorActionPreference = "Stop"

# ------------------------------------------------------------
# 1. Load deployment variables
# ------------------------------------------------------------

$variablesFile = Join-Path $PSScriptRoot "variables.ps1"

if (Test-Path $variablesFile) {
    . $variablesFile
}

function ConvertFrom-Secure([securestring]$value) {
    [System.Net.NetworkCredential]::new("", $value).Password
}

$overrides = @{
    DEPLOYMENT_TENANT_ID  = $DeploymentTenantId
    AZURE_SUBSCRIPTION_ID = $SubscriptionId
    ACR_URL               = $AcrUrl
    CUSTOMER              = $Customer
    ACR_USERNAME          = $AcrUsername
    DB_ADMIN_USER         = $DbAdminUser
    ENTRA_TENANT_ID       = $EntraTenantId
    ENTRA_CLIENT_ID       = $EntraClientId
    ENTRA_API_AUDIENCE    = $EntraApiAudience
}
foreach ($name in $overrides.Keys) {
    if (-not [string]::IsNullOrWhiteSpace($overrides[$name])) { Set-Variable -Name $name -Value $overrides[$name] }
}
if ($EntraClientSecret) { $ENTRA_CLIENT_SECRET = ConvertFrom-Secure $EntraClientSecret }
if ($AcrPassword) { $ACR_PASSWORD = ConvertFrom-Secure $AcrPassword }
if ($DbAdminPassword) { $DB_ADMIN_PASSWORD = ConvertFrom-Secure $DbAdminPassword }
if ([string]::IsNullOrWhiteSpace($DB_ADMIN_USER)) { $DB_ADMIN_USER = "sandboxadmin" }

# Prompt (hidden) for secrets that were not supplied anywhere.
if ([string]::IsNullOrWhiteSpace($ENTRA_CLIENT_SECRET)) { $ENTRA_CLIENT_SECRET = ConvertFrom-Secure (Read-Host "Entra app client secret" -AsSecureString) }
if ([string]::IsNullOrWhiteSpace($ACR_PASSWORD)) { $ACR_PASSWORD = ConvertFrom-Secure (Read-Host "ACR token password" -AsSecureString) }
if ([string]::IsNullOrWhiteSpace($DB_ADMIN_PASSWORD)) { $DB_ADMIN_PASSWORD = ConvertFrom-Secure (Read-Host "Database admin password (min 12 chars, upper, lower, digit)" -AsSecureString) }

# Terraform and the Azure SDK use the same app registration as sign-in; the ARM_* names are what they read.
$ARM_CLIENT_ID = $ENTRA_CLIENT_ID
$ARM_CLIENT_SECRET = $ENTRA_CLIENT_SECRET
$ARM_TENANT_ID = $ENTRA_TENANT_ID

$SubscriptionId = $AZURE_SUBSCRIPTION_ID

# Resource group, region and environment name: command line first, then variables.ps1, then a default.
if ([string]::IsNullOrWhiteSpace($ResourceGroup)) { $ResourceGroup = if ($RESOURCE_GROUP) { $RESOURCE_GROUP } else { "sandbox-platform" } }
if ([string]::IsNullOrWhiteSpace($Location)) { $Location = if ($LOCATION) { $LOCATION } else { "centralindia" } }
if ([string]::IsNullOrWhiteSpace($Suffix)) { $Suffix = if ($SUFFIX) { $SUFFIX } else { "sbxprod" } }

# Sandboxes are created in a separate subscription when SANDBOX_SUBSCRIPTION_ID is set.
if (-not [string]::IsNullOrWhiteSpace($SandboxSubscriptionId)) { $SANDBOX_SUBSCRIPTION_ID = $SandboxSubscriptionId }
$sandboxSubscriptionId = if ($SANDBOX_SUBSCRIPTION_ID) { $SANDBOX_SUBSCRIPTION_ID } else { $AZURE_SUBSCRIPTION_ID }
Write-Host ""
Write-Host "Azure Sandbox Platform - Deployment" -ForegroundColor Cyan
Write-Host "------------------------------------"

if ($Deploy) {
    Write-Host "Mode: ACTUAL DEPLOYMENT" -ForegroundColor Yellow
}
else {
    Write-Host "Mode: VALIDATION / WHAT-IF ONLY" -ForegroundColor Cyan
}

# ------------------------------------------------------------
# 2. Validate required variables
# ------------------------------------------------------------

$requiredVariables = @(
    "ACR_URL",
    "ACR_USERNAME",
    "ACR_PASSWORD",
    "DEPLOYMENT_TENANT_ID",
    "AZURE_SUBSCRIPTION_ID",
    "ENTRA_CLIENT_ID",
    "ENTRA_TENANT_ID",
    "ENTRA_API_AUDIENCE"
)

foreach ($variableName in $requiredVariables) {

    $variableValue = Get-Variable `
        -Name $variableName `
        -ValueOnly `
        -ErrorAction SilentlyContinue

    if ($null -eq $variableValue -or
        [string]::IsNullOrWhiteSpace([string]$variableValue)) {

        throw "Required variable is missing: $variableName"
    }
}

foreach ($guidName in @("DEPLOYMENT_TENANT_ID", "AZURE_SUBSCRIPTION_ID", "ENTRA_TENANT_ID", "ENTRA_CLIENT_ID")) {
    $parsed = [guid]::Empty
    if (-not [guid]::TryParse([string](Get-Variable -Name $guidName -ValueOnly), [ref]$parsed)) {
        throw "$guidName must be a valid GUID."
    }
}

# ------------------------------------------------------------
# 3. Validate tenant and subscription configuration
# ------------------------------------------------------------

# The Entra sign-in tenant may differ from the deployment tenant, so the two are not compared.
# The service principal's object ID (not its client ID) is what the state storage role needs.
$armPrincipalId = ""
if ($ARM_TENANT_ID -eq $DEPLOYMENT_TENANT_ID) {
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $lookup = az ad sp show --id $ARM_CLIENT_ID --query id --output tsv 2>$null
        if ($LASTEXITCODE -eq 0 -and $lookup) { $armPrincipalId = $lookup.Trim() }
    }
    catch { }
    finally { $ErrorActionPreference = $previousPreference }
}
if (-not $armPrincipalId) {
    Write-Host "Could not resolve the service principal object ID; assign it Storage Blob Data Contributor on the state storage account manually." -ForegroundColor Yellow
}

Write-Host "Configuration validation passed." -ForegroundColor Green

# ------------------------------------------------------------
# 4. Select Azure subscription
# ------------------------------------------------------------

Write-Host "Selecting Azure subscription..." -ForegroundColor Cyan

az account set --subscription $SubscriptionId

if ($LASTEXITCODE -ne 0) {
    throw "Failed to select Azure subscription."
}

# ------------------------------------------------------------
# 5. Verify Azure account and tenant
# ------------------------------------------------------------

$currentAccountJson = az account show --output json

if ($LASTEXITCODE -ne 0) {
    throw "Unable to retrieve current Azure account."
}

$currentAccount = $currentAccountJson | ConvertFrom-Json

if ($currentAccount.id -ne $SubscriptionId) {
    throw "Current Azure subscription does not match."
}

if ($currentAccount.tenantId -ne $DEPLOYMENT_TENANT_ID) {
    throw "The selected subscription belongs to tenant $($currentAccount.tenantId), not DEPLOYMENT_TENANT_ID. Run: az login --tenant $DEPLOYMENT_TENANT_ID"
}

Write-Host "Subscription and tenant verified." -ForegroundColor Green

# ------------------------------------------------------------
# 6. Ensure deployment resource group exists
# ------------------------------------------------------------

Write-Host "Checking deployment resource group..." -ForegroundColor Cyan

$resourceGroupExists = az group exists `
    --name $ResourceGroup `
    --output tsv

if ($LASTEXITCODE -ne 0) {
    throw "Unable to check deployment resource group."
}

if ($resourceGroupExists -ne "true") {

    Write-Host "Creating deployment resource group..." -ForegroundColor Cyan

    $groupArguments = @(
        "group", "create",
        "--name", $ResourceGroup,
        "--location", $Location,
        "--tags", "CreatedBy=$CreatedBy", "Purpose=$Purpose",
        "--output", "none"
    )
    az @groupArguments

    if ($LASTEXITCODE -ne 0) {
        throw "Resource group creation failed."
    }

    Write-Host "Resource group created successfully." -ForegroundColor Green
}
else {
    Write-Host "Resource group already exists." -ForegroundColor Green
}

# ------------------------------------------------------------
# 7. Validate Bicep compilation
# ------------------------------------------------------------

Write-Host "Building Bicep template..." -ForegroundColor Cyan

$templateFile = Join-Path $PSScriptRoot "main.bicep"

az bicep build --file $templateFile --stdout | Out-Null

if ($LASTEXITCODE -ne 0) {
    throw "Bicep compilation failed."
}

Write-Host "Bicep compilation successful." -ForegroundColor Green

# ------------------------------------------------------------
# 8. Prepare PostgreSQL firewall rules
# ------------------------------------------------------------

$firewallRules = @(@{ name = "AllowAzureServices"; startIpAddress = "0.0.0.0"; endIpAddress = "0.0.0.0" })

if ($null -ne $POSTGRES_FIREWALL_RULES) {
    $firewallRules = @($POSTGRES_FIREWALL_RULES)
}

# ------------------------------------------------------------
# 9. Prepare deployment parameters
# ------------------------------------------------------------

$parameters = @{
    '$schema' = 'https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#'
    contentVersion = '1.0.0.0'

    parameters = @{
        suffix = @{
            value = $Suffix
        }

        customer = @{
            value = if ($CUSTOMER) { $CUSTOMER } else { '' }
        }

        sourceAcrUrl = @{
            value = $ACR_URL
        }

        acrTokenUsername = @{
            value = $ACR_USERNAME
        }

        dbAdminUser = @{
            value = $DB_ADMIN_USER
        }

        dbAdminPassword = @{
            value = $DB_ADMIN_PASSWORD
        }

        acrTokenPassword = @{
            value = $ACR_PASSWORD
        }

        entraTenantId = @{
            value = $ENTRA_TENANT_ID
        }

        entraClientId = @{
            value = $ENTRA_CLIENT_ID
        }

        entraApiAudience = @{
            value = $ENTRA_API_AUDIENCE
        }

        azureSubscriptionId = @{
            value = $sandboxSubscriptionId
        }

        armClientId = @{
            value = $ARM_CLIENT_ID
        }

        armClientSecret = @{
            value = $ARM_CLIENT_SECRET
        }

        armTenantId = @{
            value = $ARM_TENANT_ID
        }

        armPrincipalId = @{
            value = $armPrincipalId
        }

        appInsightsConnString = @{
            value = if ($APPINSIGHTS_CONN_STRING) {
                $APPINSIGHTS_CONN_STRING
            }
            else {
                ''
            }
        }

        postgresFirewallRules = @{
            value = $firewallRules
        }
    }
}

# ------------------------------------------------------------
# 10. Create protected temporary parameter file
# ------------------------------------------------------------

$parameterFile = Join-Path `
    $env:TEMP `
    "sandbox-parameters-$([guid]::NewGuid()).json"

try {

    $jsonContent = $parameters | ConvertTo-Json -Depth 30

    $utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)

    [System.IO.File]::WriteAllText(
        $parameterFile,
        $jsonContent,
        $utf8WithoutBom
    )

    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

    $acl = Get-Acl $parameterFile
    $acl.SetAccessRuleProtection($true, $false)

    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
        $currentUser,
        "FullControl",
        "Allow"
    )

    $acl.SetAccessRule($rule)
    Set-Acl -Path $parameterFile -AclObject $acl

    # --------------------------------------------------------
    # 11. Execute Azure What-If
    # --------------------------------------------------------

    Write-Host ""
    Write-Host "Running Azure deployment What-If..." -ForegroundColor Cyan
    Write-Host "Resource Group: $ResourceGroup"
    Write-Host "Location: $Location"
    Write-Host "Environment: $Suffix"
    Write-Host ""

    az deployment group what-if `
        --name "sandbox-validation-$Suffix" `
        --resource-group $ResourceGroup `
        --template-file $templateFile `
        --parameters "@$parameterFile" `
        --result-format FullResourcePayloads

    if ($LASTEXITCODE -ne 0) {
        throw "Azure What-If validation failed."
    }

    Write-Host ""
    Write-Host "What-If completed successfully." -ForegroundColor Green

    # --------------------------------------------------------
    # 12. Actual deployment
    # --------------------------------------------------------

    if ($Deploy) {

        if (-not $Force) {
            $answer = Read-Host "Review the What-If above. Type 'yes' to deploy to resource group '$ResourceGroup'"
            if ($answer -ne "yes") {
                throw "Deployment cancelled."
            }
        }

        Write-Host ""
        Write-Host "Starting ACTUAL Azure deployment..." -ForegroundColor Yellow
        Write-Host "Resource Group: $ResourceGroup"
        Write-Host ""

        $deploymentName = "sandbox-$Suffix-$(Get-Date -Format 'yyyyMMddHHmmss')"

        az deployment group create `
            --name $deploymentName `
            --resource-group $ResourceGroup `
            --template-file $templateFile `
            --parameters "@$parameterFile" `
            --mode Incremental `
            --output none

        if ($LASTEXITCODE -ne 0) {
            throw "Azure infrastructure deployment failed. Check the deployment operations in Azure."
        }

        Write-Host ""
        Write-Host "Checking deployment status..." -ForegroundColor Cyan

        $deploymentState = az deployment group show `
            --name $deploymentName `
            --resource-group $ResourceGroup `
            --query properties.provisioningState `
            --output tsv

        if ($LASTEXITCODE -ne 0 -or $deploymentState -ne "Succeeded") {
            throw "Deployment did not reach Succeeded state. Current state: $deploymentState"
        }

        Write-Host ""
        Write-Host "AZURE INFRASTRUCTURE DEPLOYMENT SUCCEEDED!" -ForegroundColor Green
        Write-Host "Deployment Name: $deploymentName"
        Write-Host "Resource Group: $ResourceGroup"

        $outputsJson = az deployment group show `
            --name $deploymentName `
            --resource-group $ResourceGroup `
            --query properties.outputs `
            --output json

        if ($LASTEXITCODE -eq 0 -and $outputsJson) {
            $outputs = $outputsJson | ConvertFrom-Json

            Write-Host ""
            Write-Host "Register this redirect URI on the Entra sign-in app registration:" -ForegroundColor Yellow
            Write-Host "  $($outputs.entraRedirectUri.value)"
            Write-Host ""
            Write-Host "Assign these roles manually (nothing was granted automatically):" -ForegroundColor Yellow
            Write-Host "  Service principal ${ARM_CLIENT_ID}: Contributor + User Access Administrator on sandbox subscription $sandboxSubscriptionId"
        }
    }
    else {

        Write-Host ""
        Write-Host "What-If only mode." -ForegroundColor Yellow
        Write-Host "No application infrastructure was deployed."
        Write-Host "Use -Deploy to execute actual deployment."
    }
}
finally {

    # --------------------------------------------------------
    # 13. Remove temporary parameter file
    # --------------------------------------------------------

    if (Test-Path $parameterFile) {
        Remove-Item $parameterFile -Force
    }
}

Write-Host ""
Write-Host "Deployment process completed." -ForegroundColor Green
