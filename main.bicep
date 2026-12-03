targetScope = 'subscription'

@description('The Azure region to target for the deployment. Replaces {loc} in namingConvention.')
param location string = 'eastus'

@description('The environment designator for the deployment. Replaces {env} in namingConvention.')
// @allowed([
// 'test'
// 'demo'
// 'prod'
// ])

param environment string = 'demo'
@description('The workload name. Replaces {workloadName} in namingConvention.')
param workloadName string = 'redcap'
@description('The Azure resource naming convention. Include the following placeholders (case-sensitive): {workloadName}, {env}, {rtype}, {loc}, {seq}.')
param namingConvention string = '{workloadName}-{env}-{rtype}-{loc}-{seq}'
@description('A sequence number for the deployment. Used to distinguish multiple deployed versions of the same workload. Replaces {seq} in namingConvention.')
@minValue(1)
@maxValue(99)
param sequence int = 1

@description('A valid Entra ID object ID, which will be assigned RBAC permissions on the deployed resources.')
param identityObjectId string

@description('The address space for the virtual network. Subnets will be carved out. Minimum IPv4 size: /24.')
param vnetAddressSpace string
@description('URL of an immutable REDCap ZIP artifact. When specified, redcapZipSha256 must contain the expected SHA-256 hash.')
@secure()
param redcapZipUrl string = ''
@description('Expected SHA-256 hash of the REDCap ZIP artifact. Required when redcapZipUrl is specified.')
param redcapZipSha256 string = ''
@description('REDCap Community site username for downloading the REDCap zip file.')
@secure()
param redcapCommunityUsername string

@description('PHP runtime version used by the REDCap App Service.')
@allowed([
 '8.2'
 '8.3'
 '8.4'
 '8.5'
])

param phpVersion string = '8.5'

@description('REDCap Community site password for downloading the REDCap zip file.')
@secure()
param redcapCommunityPassword string
@description('The version of REDCap to download from the REDCap Community. This is not used when specifying a ZIP URL.')
param redcapVersion string = ''
@description('Path of the approved REDCap ZIP inside the private redcap-releases container. Used when redcapZipUrl is empty.')
param redcapArtifactBlobPath string = ''
@description('Whether App Service source control should run the REDCap build. deploy.ps1 disables this during private artifact staging and enables it for the final deployment pass.')
param enableAppServiceSourceControl bool = true
@description('Environment-appropriate REDCap administrator/contact display name.')
param redcapContactName string = 'REDCap Administrator'
@description('Environment-appropriate REDCap support/contact email address.')
param redcapContactEmail string = ''
@description('Github Repo URL where build scripts are downloaded from')
param scmRepoUrl string = 'https://github.com/microsoft/azure-redcap-paas'
@description('Github Repo Branch where build scripts are downloaded from')
param scmRepoBranch string = 'main'
@description('The command before build to be run on the web app with an elevated privilege. This is used to install the required packages for REDCap operation.')
param prerequisiteCommand string = 'exec bash /home/site/repository/scripts/bash/runtime-entrypoint.sh'

param deploymentTime string = utcNow()

param enableAppServicePrivateEndpoint bool = true

@description('Whether the App Service public endpoint is enabled.')
param appServicePublicNetworkAccessEnabled bool = false

@description('Public IPv4 CIDRs permitted to access REDCap and SCM/Kudu.')
param appServiceAllowedPublicIpCidrs array = []

@description('Allowed public IP CIDRs for App Service SCM/Kudu access')
param appServiceAllowedScmIpCidrs array = []

@description('The password to use for the MySQL Flexible Server admin account \'sqladmin\'.')
@secure()
param sqlPassword string

@description('Whether High Availability is enabled for the MySQL Flexible Server. Zone redundant or same zone HA is determined by the value of availabilityZonesEnabled.')
@allowed([
 'Enabled'
 'Disabled'
])

param mySqlHighAvailability string = 'Disabled'
param mySqlSkuName string = 'Standard_B1ms'

@allowed([
 'GeneralPurpose'
 'MemoryOptimized'
 'Burstable'
])

param mySqlSkuTier string = 'Burstable'

@description('The size of the MySQL Flexible Server storage in GB. This cannot be scaled down after server creation.')

param mySqlStorageSizeGB int = 20
param mySqlStorageIops int = 396

@description('The MySQL Flexible Server admin user account name. Defaults to \'sqladmin\'.')
param sqlAdmin string = 'sqladmin'

@description('The outgoing SMTP server FQDN or IP address.')
param smtpFQDN string = ''

@description('The outgoing SMTP server port.')
param smtpPort string = ''

@description('The email address to use as the sender for outgoing emails.')
param smtpFromEmailAddress string = ''

param appServiceSkuName string = 'P0v3'

@description('Determines whether availability zone redundancy is enabled for the MySQL Flexible Server and the app service. The region must support availability zones.')
param availabilityZonesEnabled bool = false
param existingPrivateDnsZonesResourceGroupId string = ''
param existingVirtualNetworkId string = ''

param appServiceTimeZone string = 'UTC'

var sequenceFormatted = format('{0:00}', sequence)
var rgNamingStructure = 'rg-${workloadName}-{rgName}-${environment}-${location}-${sequenceFormatted}'

// The name of the VNet is either a new name or the name of the existing VNet parsed from the resource ID

var vnetName = empty(existingVirtualNetworkId)

 ? nameModule[0].outputs.shortName

 : split(existingVirtualNetworkId, '/')[8]

var strgName = nameModule[1].outputs.shortName

var webAppName = nameModule[2].outputs.shortName

var kvName = nameModule[3].outputs.shortName

var sqlName = nameModule[4].outputs.shortName

var planName = nameModule[5].outputs.shortName

var uamiName = nameModule[6].outputs.shortName

var dplscrName = nameModule[7].outputs.shortName

var lawName = nameModule[8].outputs.shortName

var deploymentNameStructure = '${workloadName}-${environment}-${sequenceFormatted}-{rtype}-${deploymentTime}'

// TODO: Define type

param subnets object = {

 // TODO: Define securityRules

 // TODO: Add existingSubnetName property for existing subnet

 PrivateLinkSubnet: {
 addressPrefix: cidrSubnet(vnetAddressSpace, 27, 0)
 serviceEndpoints: [
 {

 service: 'Microsoft.KeyVault'
 locations: [
 location
 ]
 }
 {

 service: 'Microsoft.Storage'
 locations: [
 location
 ]
 }
 ]
 }

 IntegrationSubnet: {

 // Two /27 have already been created, which add up to a /26. This the second /26 (index = 1).
 addressPrefix: cidrSubnet(vnetAddressSpace, 26, 1)
 serviceEndpoints: [
 {
 service: 'Microsoft.KeyVault'
 locations: [
 location
 ]
 }
 {
 service: 'Microsoft.Storage'
 locations: [
 location
 ]
 }
 {
 service: 'Microsoft.Web'
 locations: [
 location
 ]
 }
 ]
 delegation: 'Microsoft.Web/serverFarms'
 }

 MySQLFlexSubnet: {
 // Allocate a /27 for MySQL Flexible Server to allow future growth and HA.
 addressPrefix: cidrSubnet(vnetAddressSpace, 27, 4)
 serviceEndpoints: [
 {
 service: 'Microsoft.KeyVault'
 locations: [
 location
 ]
 }
 {
 service: 'Microsoft.Storage'
 locations: [
 location
 ]
 }
 ]
 delegation: 'Microsoft.DBforMySQL/flexibleServers'
 }
}
var tags = {
 workload: workloadName
 environment: environment
}

var secrets = {
 sqlAdminName: mySqlModule.outputs.sqlAdmin
 sqlPassword: sqlPassword
 redcapCommunityUsername: redcapCommunityUsername
 redcapCommunityPassword: redcapCommunityPassword
}

var resourceTypes = [
 'vnet'
 'st'
 'app'
 'kv'
 'mysql'
 'plan'
 'uami'
 'dplscr'
 'law'
]

@batchSize(1)

module nameModule 'modules/common/createValidAzResourceName.bicep' = [
 for workload in resourceTypes: {
 name: take(replace(deploymentNameStructure, '{rtype}', 'nameGen-${workload}'), 64)
 params: {
 location: location
 environment: environment
 namingConvention: namingConvention
 resourceType: workload
 sequence: sequence
 workloadName: workloadName
 addRandomChars: 4
 }
 }

]

module artifactStorageNameModule 'modules/common/createValidAzResourceName.bicep' = {
  name: take(replace(deploymentNameStructure, '{rtype}', 'nameGen-artifacts'), 64)
  params: {
    location: location
    environment: environment
    namingConvention: '{workloadName}-{subWorkloadName}-{env}-{rtype}-{loc}-{seq}'
    resourceType: 'st'
    sequence: sequence
    workloadName: workloadName
    subWorkloadName: 'artifacts'
    addRandomChars: 4
    additionalRandomInitializer: 'artifacts'
  }
}

var artifactStorageName = artifactStorageNameModule.outputs.shortName
// Communication Services names are intentionally explicit rather than routed through
// the shared name generator, which does not currently model ACS resource types.
var communicationServiceName = '${workloadName}-${environment}-acs-${sequenceFormatted}'
var emailCommunicationServiceName = '${workloadName}-${environment}-email-${sequenceFormatted}'
var resolvedRedcapZipUrl = empty(redcapZipUrl) && !empty(redcapArtifactBlobPath)
  ? '${artifactStorageModule.outputs.blobEndpoint}redcap-releases/${redcapArtifactBlobPath}'
  : redcapZipUrl

module rolesModule './modules/common/roles.bicep' = {

 name: take(replace(deploymentNameStructure, '{rtype}', 'roles'), 64)

}

var storageAccountKeySecretName = 'storageKey'
var azureCommApiKeySecretName = 'azureCommApiKey'

// The secrets object is converted to an array using the items() function, which alphabetically sorts it

var defaultSecretNames = map(items(secrets), s => s.key)

var additionalSecretNames = [
  storageAccountKeySecretName
  azureCommApiKeySecretName
]

var secretNames = concat(defaultSecretNames, additionalSecretNames)

// The output will be in alphabetical order

// LATER: Output an object instead

module kvSecretReferencesModule './modules/common/appSvcKeyVaultRefs.bicep' = {

 name: take(replace(deploymentNameStructure, '{rtype}', 'kv-secrets'), 64)

 params: {

 keyVaultName: kvName

 secretNames: secretNames

 }

}

module virtualNetworkModule './modules/networking/main.bicep' = if (empty(existingVirtualNetworkId)) {
 name: take(replace(deploymentNameStructure, '{rtype}', 'network'), 64)
 params: {
 resourceGroupName: replace(rgNamingStructure, '{rgName}', 'network')
 virtualNetworkName: vnetName
 vnetAddressPrefix: vnetAddressSpace
 location: location
 subnets: subnets
 customDnsIPs: []
 tags: tags
 customTags: {
 workloadType: 'networking'
 }

 deploymentNameStructure: deploymentNameStructure
 }
}

module monitoring './modules/monitoring/main.bicep' = {
 name: take(replace(deploymentNameStructure, '{rtype}', 'monitoring'), 64)
 params: {
 resourceGroupName: replace(rgNamingStructure, '{rgName}', 'management')
 appInsightsName: 'appInsights-${webAppName}'
 logAnalyticsWorkspaceName: lawName
 logAnalyticsWorkspaceSku: 'PerGB2018'
 retentionInDays: 30
 location: location
 tags: tags
customTags: {
  workloadType: 'management'
}

 deploymentNameStructure: deploymentNameStructure

 }

}

var privateEndpointSubnetId = empty(existingVirtualNetworkId)

 ? virtualNetworkModule.outputs.subnets.PrivateLinkSubnet.id

 : '${existingVirtualNetworkId}/subnets/${subnets.PrivateLinkSubnet.existingSubnetName}'

var virtualNetworkId = empty(existingVirtualNetworkId)

 ? virtualNetworkModule.outputs.virtualNetworkId

 : existingVirtualNetworkId

module storageAccountModule './modules/storage/main.bicep' = {
 name: take(replace(deploymentNameStructure, '{rtype}', 'storage'), 64)
 params: {
  resourceGroupName: replace(rgNamingStructure, '{rgName}', 'data')
 location: location
 storageAccountName: strgName
 peSubnetId: privateEndpointSubnetId
 storageContainerName: 'redcap'
 kind: 'StorageV2'
 storageAccountSku: 'Standard_LRS'
 virtualNetworkId: virtualNetworkId
 privateDnsZoneName: 'privatelink.blob.${az.environment().suffixes.storage}'
 existingPrivateDnsZonesResourceGroupId: existingPrivateDnsZonesResourceGroupId
 tags: tags
customTags: {
  workloadType: 'data'
}
 deploymentNameStructure: deploymentNameStructure
 keyVaultSecretName: storageAccountKeySecretName
 keyVaultId: keyVaultModule.outputs.id

 }

}

module keyVaultModule './modules/kv/main.bicep' = {
 name: take(replace(deploymentNameStructure, '{rtype}', 'keyVault'), 64)
 params: {
resourceGroupName: replace(rgNamingStructure, '{rgName}', 'management')
 keyVaultName: kvName
 location: location
 tags: tags
customTags: {
  workloadType: 'management'
}

 peSubnetId: privateEndpointSubnetId
 virtualNetworkId: virtualNetworkId
 existingPrivateDnsZonesResourceGroupId: existingPrivateDnsZonesResourceGroupId
 roleAssignments: [
 {

 RoleDefinitionId: rolesModule.outputs.roles['Key Vault Administrator']
 objectId: identityObjectId
 }
 {

 RoleDefinitionId: rolesModule.outputs.roles['Key Vault Secrets User']
 objectId: uamiModule.outputs.principalId
 principtalType: 'ServicePrincipal'

 }

 ]

 privateDnsZoneName: 'privatelink.vaultcore.azure.net'
 secrets: secrets
 deploymentNameStructure: deploymentNameStructure

 }

}

module mySqlModule './modules/sql/main.bicep' = {
 name: take(replace(deploymentNameStructure, '{rtype}', 'mysql'), 64)
 params: {
resourceGroupName: replace(rgNamingStructure, '{rgName}', 'data')
 flexibleSqlServerName: sqlName
 location: location
 tags: tags

customTags: {
  workloadType: 'data'
}
 skuName: mySqlSkuName
 SkuTier: mySqlSkuTier
 StorageSizeGB: mySqlStorageSizeGB
 StorageIops: mySqlStorageIops
 peSubnetId: empty(existingVirtualNetworkId)

 ? virtualNetworkModule.outputs.subnets.MySQLFlexSubnet.id

 : '${existingVirtualNetworkId}/subnets/${subnets.MySQLFlexSubnet.existingSubnetName}'

 privateDnsZoneName: 'privatelink.mysql.database.azure.com'
 existingPrivateDnsZonesResourceGroupId: existingPrivateDnsZonesResourceGroupId
 sqlAdminUser: sqlAdmin
 sqlAdminPasword: sqlPassword
 mysqlVersion: '8.0.21'

 // TODO: Consider using workloadname + 'db'

 databaseName: 'redcapdb'
 highAvailability: mySqlHighAvailability
 availabilityZonesEnabled: availabilityZonesEnabled
 roles: rolesModule.outputs.roles
 uamiId: uamiModule.outputs.id
 uamiPrincipalId: uamiModule.outputs.principalId
 deploymentScriptName: dplscrName

 // Required charset and collation for REDCap

 database_charset: 'utf8'
 database_collation: 'utf8_general_ci'
 virtualNetworkId: virtualNetworkId
 deploymentNameStructure: deploymentNameStructure

 }

}

resource webAppResourceGroup 'Microsoft.Resources/resourceGroups@2023-07-01' = {

 name: replace(rgNamingStructure, '{rgName}', 'web')
 location: location
 tags: union(tags, {
 workloadType: 'web'
 })

}

module webAppModule './modules/webapp/main.bicep' = {

 name: take(replace(deploymentNameStructure, '{rtype}', 'appService'), 64)
 scope: webAppResourceGroup
 params: {
 webAppName: webAppName
 appServicePlanName: planName
 location: location
 skuName: appServiceSkuName
 peSubnetId: privateEndpointSubnetId
 appInsights_connectionString: monitoring.outputs.appInsightsResourceId
 appInsights_instrumentationKey: monitoring.outputs.appInsightsInstrumentationKey
 linuxFxVersion: 'PHP|${phpVersion}'
 tags: tags
 customTags: {
 workloadType: 'webApp'
 }
publicNetworkAccessEnabled: appServicePublicNetworkAccessEnabled

allowedPublicIpCidrs: appServiceAllowedPublicIpCidrs
allowedScmIpCidrs: appServiceAllowedScmIpCidrs

 existingPrivateDnsZonesResourceGroupId: existingPrivateDnsZonesResourceGroupId
 privateDnsZoneName: 'privatelink.azurewebsites.net'
 virtualNetworkId: virtualNetworkId
 redcapZipUrl: resolvedRedcapZipUrl
 redcapZipSha256: redcapZipSha256
 dbHostName: mySqlModule.outputs.fqdn
 dbName: mySqlModule.outputs.databaseName
 dbUserNameSecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[2]
 dbPasswordSecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[3]
 redcapCommunityUsernameSecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[1]
 redcapCommunityPasswordSecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[0]
 redcapVersion: redcapVersion
 redcapContactName: redcapContactName
 redcapContactEmail: redcapContactEmail
 enableSourceControlDeployment: enableAppServiceSourceControl
 azureCommApiKeySecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[5]
 storageAccountKeySecretRef: kvSecretReferencesModule.outputs.keyVaultRefs[4]
 storageAccountContainerName: storageAccountModule.outputs.containerName
 storageAccountName: storageAccountModule.outputs.name

 // Enable VNet integration
 integrationSubnetId: empty(existingVirtualNetworkId)
 ? virtualNetworkModule.outputs.subnets.IntegrationSubnet.id
 : '${existingVirtualNetworkId}/subnets/${subnets.IntegrationSubnet.existingSubnetName}'

 scmRepoUrl: scmRepoUrl
 scmRepoBranch: scmRepoBranch
 prerequisiteCommand: prerequisiteCommand

 smtpFQDN: smtpFQDN
 smtpFromEmailAddress: smtpFromEmailAddress
 smtpPort: smtpPort

 deploymentNameStructure: deploymentNameStructure

uamiId: uamiModule.outputs.id
uamiClientId: uamiModule.outputs.clientId

availabilityZonesEnabled: availabilityZonesEnabled

 enablePrivateEndpoint: enableAppServicePrivateEndpoint

 timeZone: appServiceTimeZone
 }
}

module uamiModule 'modules/uami/main.bicep' = {
 name: take(replace(deploymentNameStructure, '{rtype}', 'uami'), 64)
 scope: webAppResourceGroup
 params: {
 tags: tags
 location: location
 uamiName: uamiName
 }
}

resource managementResourceGroup 'Microsoft.Resources/resourceGroups@2023-07-01' existing = {
  name: replace(rgNamingStructure, '{rgName}', 'management')
}

module artifactStorageModule './modules/artifacts/main.bicep' = {
  name: take(replace(deploymentNameStructure, '{rtype}', 'artifacts'), 64)
  scope: managementResourceGroup
  params: {
    location: location
    storageAccountName: artifactStorageName
    containerName: 'redcap-releases'
    readerPrincipalId: uamiModule.outputs.principalId
    publisherPrincipalId: identityObjectId
    peSubnetId: privateEndpointSubnetId
    privateDnsZoneId: storageAccountModule.outputs.privateDnsZoneId
    storageBlobDataReaderRoleId: rolesModule.outputs.roles['Storage Blob Data Reader']
    storageBlobDataContributorRoleId: rolesModule.outputs.roles['Storage Blob Data Contributor']
    tags: union(tags, {
      workloadType: 'management'
      component: 'artifacts'
    })
  }
  dependsOn: [
    monitoring
    keyVaultModule
  ]
}

resource emailResourceGroup 'Microsoft.Resources/resourceGroups@2023-07-01' = {
  name: replace(rgNamingStructure, '{rgName}', 'email')
  location: location
  tags: union(tags, {
    workloadType: 'email'
  })
}

module emailModule './modules/email/main.bicep' = {
  name: take(replace(deploymentNameStructure, '{rtype}', 'email'), 64)
  scope: emailResourceGroup
  params: {
    communicationServiceName: communicationServiceName
    emailServiceName: emailCommunicationServiceName
    dataLocation: 'United States'
    senderUsername: 'DoNotReply'
    senderDisplayName: 'DoNotReply'
    tags: union(tags, {
      workloadType: 'email'
      component: 'communication'
    })
  }
}

module acsKeyVaultSecretModule './modules/kv/kvSecrets.bicep' = {
  name: take(replace(deploymentNameStructure, '{rtype}', 'kv-acs-key'), 64)
  scope: managementResourceGroup
  params: {
    keyVaultName: kvName
    secrets: {
      '${azureCommApiKeySecretName}': emailModule.outputs.primaryKey
    }
  }
  dependsOn: [
    keyVaultModule
  ]
}

// Values consumed by deploy.ps1 for post-provision ACS bootstrap and private artifact staging.
output webAppUrl string = webAppModule.outputs.webAppUrl
output webAppName string = webAppName
output webAppResourceGroupName string = webAppResourceGroup.name
output communicationServiceName string = emailModule.outputs.communicationServiceName
output emailServiceName string = emailModule.outputs.emailServiceName
output emailResourceGroupName string = emailResourceGroup.name
output senderUsername string = emailModule.outputs.senderUsername
output redcapContactName string = redcapContactName
output redcapContactEmail string = redcapContactEmail
output artifactStorageAccountName string = artifactStorageModule.outputs.storageAccountName
output artifactContainerName string = artifactStorageModule.outputs.containerName
output redcapArtifactBlobPath string = redcapArtifactBlobPath
output redcapArtifactBlobUrl string = empty(redcapArtifactBlobPath)
  ? ''
  : '${artifactStorageModule.outputs.blobEndpoint}${artifactStorageModule.outputs.containerName}/${redcapArtifactBlobPath}'
