param location string = resourceGroup().location
param webAppName string
param appServicePlanName string
param skuName string
param linuxFxVersion string
param dbHostName string
#disable-next-line secure-secrets-in-params
param dbUserNameSecretRef string
param tags object
param customTags object
param dbName string
param peSubnetId string
param privateDnsZoneName string
param virtualNetworkId string
param integrationSubnetId string
param availabilityZonesEnabled bool = false
param smtpFQDN string = ''
param smtpPort string = ''
param smtpFromEmailAddress string = ''
#disable-next-line secure-secrets-in-params
param storageAccountKeySecretRef string

#disable-next-line secure-secrets-in-params
param azureCommApiKeySecretRef string

param storageAccountName string
param storageAccountContainerName string
param appInsights_connectionString string
param appInsights_instrumentationKey string
param enablePrivateEndpoint bool
param publicNetworkAccessEnabled bool = false
param allowedPublicIpCidrs array = []
param allowedScmIpCidrs array = []
param scmRepoUrl string
param scmRepoBranch string
@secure()
param redcapZipUrl string
param redcapZipSha256 string = ''
param redcapVersion string = ''
param redcapContactName string
param redcapContactEmail string
param enableSourceControlDeployment bool = true
#disable-next-line secure-secrets-in-params
param redcapCommunityUsernameSecretRef string
#disable-next-line secure-secrets-in-params
param redcapCommunityPasswordSecretRef string
param prerequisiteCommand string
param existingPrivateDnsZonesResourceGroupId string = ''
param timeZone string = 'UTC'
param uamiId string
param uamiClientId string
// Disabling this check because this is not a secret; it's a reference to Key Vault
#disable-next-line secure-secrets-in-params
param dbPasswordSecretRef string
param deploymentNameStructure string

var mergeTags = union(tags, customTags)

module appService 'webapp.bicep' = {
  name: take(replace(deploymentNameStructure, '{rtype}', 'planAndApp'), 64)
  params: {
    webAppName: webAppName
    appServicePlanName: appServicePlanName
    location: location
    skuName: skuName
    linuxFxVersion: linuxFxVersion
    tags: mergeTags
    dbHostName: dbHostName
    dbName: dbName
    dbPasswordSecretRef: dbPasswordSecretRef
    dbUserNameSecretRef: dbUserNameSecretRef
    peSubnetId: peSubnetId
    privateDnsZoneId: empty(existingPrivateDnsZonesResourceGroupId)
      ? privateDns.outputs.privateDnsId
      : '${existingPrivateDnsZonesResourceGroupId}/providers/Microsoft.Network/privateDnsZones/${privateDnsZoneName}'
    integrationSubnetId: integrationSubnetId
    publicNetworkAccessEnabled: publicNetworkAccessEnabled
    allowedPublicIpCidrs: allowedPublicIpCidrs
    allowedScmIpCidrs: allowedScmIpCidrs
    appInsights_connectionString: appInsights_connectionString
    appInsights_instrumentationKey: appInsights_instrumentationKey
    redcapZipUrl: redcapZipUrl
    redcapZipSha256: redcapZipSha256
    redcapCommunityUsernameSecretRef: redcapCommunityUsernameSecretRef
    redcapCommunityPasswordSecretRef: redcapCommunityPasswordSecretRef
    redcapVersion: redcapVersion
    redcapContactName: redcapContactName
    redcapContactEmail: redcapContactEmail
    enableSourceControlDeployment: enableSourceControlDeployment
    scmRepoUrl: scmRepoUrl
    scmRepoBranch: scmRepoBranch
    prerequisiteCommand: prerequisiteCommand
    storageAccountContainerName: storageAccountContainerName
    storageAccountKeySecretRef: storageAccountKeySecretRef
    azureCommApiKeySecretRef: azureCommApiKeySecretRef
    storageAccountName: storageAccountName
    smtpFQDN: smtpFQDN
    smtpFromEmailAddress: smtpFromEmailAddress
    smtpPort: smtpPort
    uamiId: uamiId
    uamiClientId: uamiClientId
    availabiltyZonesEnabled: availabilityZonesEnabled
    enablePrivateEndpoint: enablePrivateEndpoint
    timeZone: timeZone
  }
}

module privateDns '../pdns/main.bicep' = if (empty(existingPrivateDnsZonesResourceGroupId)) {
  name: take(replace(deploymentNameStructure, '{rtype}', 'app-dns'), 64)
  params: {
    privateDnsZoneName: privateDnsZoneName
    virtualNetworkId: virtualNetworkId
    tags: mergeTags
  }
}

output webAppUrl string = appService.outputs.webAppUrl
