
@description('Name of the customer Storage Account used for Terraform state')
param storageAccountName string

@description('Principal ID of the worker User-Assigned Managed Identity')
param terraformPrincipalId string

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' existing = {
  name: storageAccountName
}

var storageBlobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'

resource terraformStorageRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(
    storageAccount.id,
    terraformPrincipalId,
    storageBlobDataContributorRoleId
  )
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      storageBlobDataContributorRoleId
    )
    principalId: terraformPrincipalId
    principalType: 'ServicePrincipal'
  }
}

output storageAccountId string = storageAccount.id
output terraformPrincipalId string = terraformPrincipalId
output assignedRole string = 'Storage Blob Data Contributor'
output roleAssignmentId string = terraformStorageRoleAssignment.id
