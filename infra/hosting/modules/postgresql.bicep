
@description('Azure region for resource deployment')
param location string

@description('PostgreSQL Flexible Server name')
param serverName string

@description('PostgreSQL database name')
param databaseName string

@description('PostgreSQL administrator username')
param adminUsername string

@description('PostgreSQL administrator password')
@secure()
param adminPassword string

@description('PostgreSQL SKU name')
param skuName string = 'Standard_D2ds_v4'

@description('Storage size in GB')
@minValue(32)
@maxValue(16384)
param storageSizeGB int = 32

@description('Backup retention days')
@minValue(7)
@maxValue(35)
param backupRetentionDays int = 7

@description('Enable geo-redundant backups')
param geoRedundantBackup bool = false

@description('Approved public IPv4 firewall rules')
param firewallRules array = []

@description('Resource tags')
param tags object = {}

// Deploy PostgreSQL Flexible Server with public networking
resource postgresServer 'Microsoft.DBforPostgreSQL/flexibleServers@2026-10-01' = {
  name: serverName
  location: location
  tags: tags
  sku: {
    name: skuName
    tier: contains(skuName, 'Standard_B') ? 'Burstable' : 'GeneralPurpose'
  }
  properties: {
    administratorLogin: adminUsername
    administratorLoginPassword: adminPassword
    version: '18'
    storage: {
      storageSizeGB: storageSizeGB
    }
    backup: {
      backupRetentionDays: backupRetentionDays
      geoRedundantBackup: geoRedundantBackup ? 'Enabled' : 'Disabled'
    }
    network: {}
    highAvailability: {
      mode: 'Disabled'
    }
  }
}

// Child operations on a flexible server must run one at a time, otherwise ARM returns ServerIsBusy.
resource database 'Microsoft.DBforPostgreSQL/flexibleServers/databases@2026-10-01' = {
  parent: postgresServer
  name: databaseName
  properties: {
    charset: 'UTF8'
    collation: 'en_US.utf8'
  }
}

resource serverConfig 'Microsoft.DBforPostgreSQL/flexibleServers/configurations@2026-10-01' = {
  parent: postgresServer
  name: 'max_connections'
  properties: {
    value: '100'
    source: 'user-override'
  }
  dependsOn: [
    database
  ]
}

@batchSize(1)
resource postgresFirewallRules 'Microsoft.DBforPostgreSQL/flexibleServers/firewallRules@2022-12-01' = [for rule in firewallRules: {
  parent: postgresServer
  name: rule.name
  properties: {
    startIpAddress: rule.startIpAddress
    endIpAddress: rule.endIpAddress
  }
  dependsOn: [
    serverConfig
  ]
}]

output serverId string = postgresServer.id
output serverName string = postgresServer.name
output serverFqdn string = postgresServer.properties.fullyQualifiedDomainName
output databaseName string = database.name
output administratorLogin string = adminUsername
