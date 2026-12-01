# Copy to variables.ps1 (gitignored) and fill in real values. Never commit variables.ps1.

# Tenant and subscription where the platform is deployed and sandboxes are created.
# Run: az login --tenant <DEPLOYMENT_TENANT_ID>
$DEPLOYMENT_TENANT_ID  = "00000000-0000-0000-0000-000000000000"
$AZURE_SUBSCRIPTION_ID = "00000000-0000-0000-0000-000000000000"

# Customer name: images are pulled from <customer>/sandbox-api, <customer>/sandbox-worker and <customer>/sandbox-ui
$CUSTOMER     = "<customer>"

# Pull token for the vendor registry (supplied with the package)
$ACR_URL      = "<registry>.azurecr.io"
$ACR_USERNAME = "<token-name>"
$ACR_PASSWORD = "<token-password>"

# Database admin login (password auth). Leave the password empty to be prompted.
$DB_ADMIN_USER     = "sandboxadmin"
$DB_ADMIN_PASSWORD = "<db-password>"

# App registration used for sign-in, Terraform and the Azure SDK (one registration, one secret)
$ENTRA_TENANT_ID     = "00000000-0000-0000-0000-000000000000"
$ENTRA_CLIENT_ID     = "00000000-0000-0000-0000-000000000000"
$ENTRA_CLIENT_SECRET = "<client-secret>"
$ENTRA_API_AUDIENCE  = "<api-audience>"

# Optional
$APPINSIGHTS_CONN_STRING = ""
# Default allows Azure services (0.0.0.0). List approved egress ranges to tighten it, e.g.
# $POSTGRES_FIREWALL_RULES = @(@{ name = "office"; startIpAddress = "203.0.113.10"; endIpAddress = "203.0.113.10" })
