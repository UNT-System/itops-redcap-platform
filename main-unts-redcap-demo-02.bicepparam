using './main.bicep'

// These parameters might have acceptable defaults.
param location = 'southcentralus'
param environment = 'demo'
param workloadName = 'redcap'
param namingConvention = '{workloadName}-{env}-{rtype}-{loc}-{seq}'
param sequence = 2

// Match the PHP runtime validated for the REDCap platform.
param phpVersion = '8.5'

// These parameters should be modified for your environment
param identityObjectId = 'edc3bec0-2d45-495d-ab8c-6a0de54c051c'
param vnetAddressSpace = '10.240.20.0/24'

// DEMO application access is restricted to authoritative UNT GlobalProtect
// public egress CIDRs. Do not add personal/public commissioning addresses.
param appServicePublicNetworkAccessEnabled = true

param appServiceAllowedPublicIpCidrs = [
  '129.120.67.216/32'
]

// Temporary commissioning restriction. Replace with the authoritative
// administrative VPN egress CIDRs before DEMO customer onboarding.

param appServiceAllowedScmIpCidrs = [
  '129.120.67.2/32'
  '129.120.67.216/32'
  '172.58.183.236/32'
]

// TEST v2 uses the approved private release artifact. redcapZipUrl remains empty;
// the template derives its URL from the artifact storage account and blob path.
// deploy.ps1 derives the private Blob URL from this immutable release path. Supply
// -RedcapArtifactPath when deploying so it can verify and stage the approved ZIP.
param redcapZipUrl = ''
param redcapArtifactBlobPath = '17.5.11/redcap17.5.11.zip'

// Expected SHA-256 for the approved REDCap 17.5.11 release artifact.
param redcapZipSha256 = 'A4E487A6700750BF90138DBCAB6A87B97BC93C71382F31F1D6132ACBDE086D54'

param redcapVersion = '17.5.11'
// -- OR --
param redcapCommunityUsername = ''
param redcapCommunityPassword = ''

// These values are used to configure the App Service Deployment Center.
// The defaults below are the Microsoft-maintained Azure REDCap PaaS repository.
// However, you should consider forking that repository and referencing your fork.
// If not specified, the deployment will use the Microsoft-maintained Azure REDCap PaaS repository.
param scmRepoUrl = 'https://github.com/UNT-System/itops-redcap-platform'
param scmRepoBranch = 'feature/unts-demo-v3-redcap-17.5'
param enableAppServiceSourceControl = true

// Environment-aware REDCap Control Center contact values. The service mailbox is
// shared across environments; the display name identifies this DEMO instance.
param redcapContactName = 'UNT System REDCap DEMO Administrator'
param redcapContactEmail = 'redcap@untsystem.edu'

// Specify the values for the SMTP host REDCap will use to send emails.
// These values may be left blank if you will not use SMTP for email notifications.
param smtpFQDN = ''
// Be aware of possible restrictions to using SMTP port 25 in Azure.
// See https://learn.microsoft.com/azure/virtual-network/troubleshoot-outbound-smtp-connectivity
param smtpPort = '587'
param smtpFromEmailAddress = ''

// ** Do not specify anything here! **
// This parameter is required to ensure the parameter file is valid, but should be blank so the password doesn't leak.
// A new password is generated for each deployment and stored in Key Vault.
param sqlPassword = ''

// param existingVirtualNetworkId = '/subscriptions/c236b7b3-dec1-47a6-856c-8c1f45d88575/resourceGroups/redcap-networkexisting-test-rg-cnc-01/providers/Microsoft.Network/virtualNetworks/redcap-existing-demo-vnet-cnc-01'
// param existingPrivateDnsZonesResourceGroupId = '/subscriptions/c236b7b3-dec1-47a6-856c-8c1f45d88575/resourceGroups/redcap-networkexisting-test-rg-cnc-01'

// param subnets = {
//   PrivateLinkSubnet: {
//     existingSubnetName: 'PlSubnet'
//   }
//   MySQLFlexSubnet: {
//     existingSubnetName: 'SqlSubnet'
//   }
//   IntegrationSubnet: {
//     existingSubnetName: 'WebAppSubnet'
//   }
// }

// param mySqlSkuTier = 'GeneralPurpose'
// param mySqlHighAvailability = 'Enabled'
// param mySqlSkuName = 'Standard_D4ds_v4'
// param availabilityZonesEnabled = true
// param mySqlStorageSizeGB = 200
// param mySqlStorageIops = 1200

// param appServiceTimeZone = 'UTC'
