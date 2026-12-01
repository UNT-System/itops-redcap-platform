param webAppName string
param appServicePlanName string
param location string
param skuName string
param tags object
param linuxFxVersion string

param dbHostName string
param dbName string
#disable-next-line secure-secrets-in-params
param dbUserNameSecretRef string
#disable-next-line secure-secrets-in-params
param dbPasswordSecretRef string

@description('Whether the App Service public endpoint is enabled.')
param publicNetworkAccessEnabled bool = false

@description('IPv4 CIDRs permitted to access the App Service public endpoint.')
param allowedPublicIpCidrs array = []

@description('Allowed public IP CIDRs for SCM/Kudu access')
param allowedScmIpCidrs array = []

param peSubnetId string
param privateDnsZoneId string
param integrationSubnetId string
@secure()
param redcapZipUrl string
param redcapZipSha256 string = ''
#disable-next-line secure-secrets-in-params
param redcapCommunityUsernameSecretRef string
#disable-next-line secure-secrets-in-params
param redcapCommunityPasswordSecretRef string
param redcapVersion string = ''
param redcapContactName string
param redcapContactEmail string
param enableSourceControlDeployment bool = true
param scmRepoUrl string
param scmRepoBranch string
param prerequisiteCommand string

param appInsights_connectionString string
param appInsights_instrumentationKey string

param availabiltyZonesEnabled bool = false
param enablePrivateEndpoint bool

param smtpFQDN string = ''
param smtpPort string = ''
param smtpFromEmailAddress string = ''

param timeZone string = 'UTC'

// This is not a secret, it's a Key Vault reference
#disable-next-line secure-secrets-in-params
param storageAccountKeySecretRef string
param storageAccountName string
param storageAccountContainerName string
// This is not a secret, it's a Key Vault reference
#disable-next-line secure-secrets-in-params
param azureCommApiKeySecretRef string
param minTlsVersion string = '1.2'

param uamiId string
param uamiClientId string

resource appSrvcPlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  tags: tags
  sku: {
    name: skuName
  }
  kind: 'linux'
  properties: {
    reserved: true
    zoneRedundant: availabiltyZonesEnabled
  }
}

var DBSslCa = '/etc/ssl/certs/ca-certificates.crt'

resource webApp 'Microsoft.Web/sites@2023-12-01' = {
  name: webAppName
  location: location
  tags: tags
  properties: {
    httpsOnly: true
    publicNetworkAccess: publicNetworkAccessEnabled ? 'Enabled' : 'Disabled'
    endToEndEncryptionEnabled: true
    serverFarmId: appSrvcPlan.id
    virtualNetworkSubnetId: integrationSubnetId
    keyVaultReferenceIdentity: uamiId

    siteConfig: {
      alwaysOn: true
      http20Enabled: true

      linuxFxVersion: linuxFxVersion
      minTlsVersion: minTlsVersion
      ftpsState: 'FtpsOnly'
      appCommandLine: prerequisiteCommand
      appSettings: [
        // REDCap runtime settings
        {
          name: 'DBHostName'
          value: dbHostName
        }
        {
          name: 'DBName'
          value: dbName
        }
        {
          name: 'DBUserName'
          value: dbUserNameSecretRef
        }
        {
          name: 'DBPassword'
          value: dbPasswordSecretRef
        }
        // REDCap deployment settings
        {
          name: 'redcapAppZip'
          value: redcapZipUrl
        }
        {
          name: 'redcapAppZipSha256'
          value: redcapZipSha256
        }
        {
          name: 'zipVersion'
          value: redcapVersion
        }
        {
          name: 'redcapCommunityUsername'
          value: redcapCommunityUsernameSecretRef
        }
        {
          name: 'redcapCommunityPassword'
          value: redcapCommunityPasswordSecretRef
        }
        {
          name: 'DBSslCa'
          value: DBSslCa
        }
        // SMTP, possibly legacy settings
        {
          name: 'smtpFQDN'
          value: smtpFQDN
        }
        {
          name: 'smtpPort'
          value: smtpPort
        }
        {
          name: 'fromEmailAddress'
          value: smtpFromEmailAddress
        }
        // END SMTP
        // Azure Communication Services
        {
          name: 'AzureCommApiKey'
          value: azureCommApiKeySecretRef
        }
        {
          name: 'AzureCommApiEndpoint'
          value: ''
        }
        {
          name: 'AzureCommFromEmail'
          value: ''
        }
        // END Azure Communication Services
        // REDCap environment contact settings
        {
          name: 'RedcapContactName'
          value: redcapContactName
        }
        {
          name: 'RedcapContactEmail'
          value: redcapContactEmail
        }
        {
          name: 'APPINSIGHTS_INSTRUMENTATIONKEY'
          value: appInsights_instrumentationKey
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsights_connectionString
        }
        {
          name: 'SCM_DO_BUILD_DURING_DEPLOYMENT'
          value: '1'
        }
        {
          name: 'SCM_POST_DEPLOYMENT_ACTIONS_PATH'
          value: 'scripts/kudu'
        }
        // EDOC configuration, used during deployment only
        {
          name: 'StorageKey'
          value: storageAccountKeySecretRef
        }
        {
          name: 'StorageAccount'
          value: storageAccountName
        }
        {
          name: 'StorageContainerName'
          value: storageAccountContainerName
        }
        // END EDOC
        {
          name: 'ENABLE_DYNAMIC_INSTALL'
          value: 'true'
        }
        {
          // Ensure /home/site/ini/redcap.ini and /home/site/ini/extensions.ini gets processed
          name: 'PHP_INI_SCAN_DIR'
          value: '/usr/local/etc/php/conf.d:/home/site/ini'
        }
        {
          name: 'AZURE_CLIENT_ID'
          value: uamiClientId
        }
        {
          name: 'WEBSITE_TIME_ZONE'
          value: timeZone
        }
      ]
      ipSecurityRestrictionsDefaultAction: publicNetworkAccessEnabled ? 'Deny' : 'Allow'
      scmIpSecurityRestrictionsDefaultAction: publicNetworkAccessEnabled ? 'Deny' : 'Allow'
      scmIpSecurityRestrictionsUseMain: false

      ipSecurityRestrictions: [
        for (cidr, i) in allowedPublicIpCidrs: {
          name: 'Allowed-Public-IP-${i + 1}'
          ipAddress: cidr
          action: 'Allow'
          priority: 100 + i
          description: 'Approved administrative public IP CIDR'
        }
      ]

      scmIpSecurityRestrictions: [
        for (cidr, i) in allowedScmIpCidrs: {
          name: 'Allowed-SCM-IP-${i + 1}'
          ipAddress: cidr
          action: 'Allow'
          priority: 100 + i
          description: 'Approved SCM administrative CIDR'
        }
      ]
    }
  }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uamiId}': {}
    }
  }
}

// SCM Basic Authentication is required when using the App Service Build Service
// Per https://learn.microsoft.com/en-us/azure/app-service/deploy-continuous-deployment?tabs=github%2Cappservice#what-are-the-build-providers
resource basicScmCredentials 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2023-12-01' = {
  parent: webApp
  name: 'scm'
  properties: {
    allow: true
  }
}

resource sourcecontrol 'Microsoft.Web/sites/sourcecontrols@2023-12-01' = if (enableSourceControlDeployment) {
  parent: webApp
  name: 'web'
  properties: {
    repoUrl: scmRepoUrl
    branch: scmRepoBranch
    isManualIntegration: true
  }
  dependsOn: [privateDnsZoneGroupsWebApp]
}

resource peWebApp 'Microsoft.Network/privateEndpoints@2022-07-01' = if (enablePrivateEndpoint) {
  name: 'pe-${webApp.name}'
  location: location
  properties: {
    subnet: {
      id: peSubnetId
    }
    privateLinkServiceConnections: [
      {
        name: 'pe-${webApp.name}'
        properties: {
          privateLinkServiceId: webApp.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource privateDnsZoneGroupsWebApp 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2022-07-01' = if (enablePrivateEndpoint) {
  name: 'privatednszonegroup'
  parent: peWebApp
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'pe-${webAppName}'
        properties: {
          privateDnsZoneId: privateDnsZoneId
        }
      }
    ]
  }
}

output webAppUrl string = webApp.properties.defaultHostName
