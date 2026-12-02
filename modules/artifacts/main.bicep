targetScope = 'resourceGroup'

param location string = resourceGroup().location

@description('Globally unique name of the storage account used for immutable REDCap release artifacts.')
param storageAccountName string

@description('Blob container containing approved REDCap release artifacts.')
param containerName string = 'redcap-releases'

@description('Principal ID of the managed identity granted read-only access to REDCap release artifacts.')
param readerPrincipalId string

@description('Principal ID permitted to publish approved REDCap release artifacts.')
param publisherPrincipalId string

@description('Resource ID of the subnet used for the artifact storage private endpoint.')
param peSubnetId string

@description('Resource ID of the existing Blob private DNS zone.')
param privateDnsZoneId string

@description('Storage Blob Data Reader role definition resource ID.')
param storageBlobDataReaderRoleId string

@description('Storage Blob Data Contributor role definition resource ID.')
param storageBlobDataContributorRoleId string

param tags object

@description('Number of days deleted blobs and containers can be recovered.')
@minValue(1)
@maxValue(365)
param softDeleteRetentionDays int = 30

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    publicNetworkAccess: 'Enabled'
  }
}

resource blobService 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storageAccount
  name: 'default'
  properties: {
    isVersioningEnabled: true
    deleteRetentionPolicy: {
      enabled: true
      days: softDeleteRetentionDays
    }
    containerDeleteRetentionPolicy: {
      enabled: true
      days: softDeleteRetentionDays
    }
  }
}

resource releaseContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobService
  name: containerName
  properties: {
    publicAccess: 'None'
  }
}

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2022-07-01' = {
  name: 'pe-${storageAccountName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: peSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${storageAccountName}'
        properties: {
          privateLinkServiceId: storageAccount.id
          groupIds: [
            'blob'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2022-07-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'pe-${storageAccountName}'
        properties: {
          privateDnsZoneId: privateDnsZoneId
        }
      }
    ]
  }
}

resource artifactReaderRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(releaseContainer.id, readerPrincipalId, storageBlobDataReaderRoleId)
  scope: releaseContainer
  properties: {
    roleDefinitionId: storageBlobDataReaderRoleId
    principalId: readerPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource artifactPublisherRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(releaseContainer.id, publisherPrincipalId, storageBlobDataContributorRoleId)
  scope: releaseContainer
  properties: {
    roleDefinitionId: storageBlobDataContributorRoleId
    principalId: publisherPrincipalId
  }
}

output storageAccountId string = storageAccount.id
output storageAccountName string = storageAccount.name
output containerName string = releaseContainer.name
output blobEndpoint string = storageAccount.properties.primaryEndpoints.blob
