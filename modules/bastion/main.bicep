@description('Name of the Azure Bastion host.')
param bastionName string

@description('Name of the Standard public IP address used by Azure Bastion.')
param publicIpName string

@description('Azure region for Azure Bastion and its public IP address.')
param location string

@description('Resource ID of the exact AzureBastionSubnet subnet.')
param azureBastionSubnetId string

@description('Tags applied to Azure Bastion and its public IP address.')
param tags object = {}

resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2022-07-01' = {
  name: publicIpName
  location: location
  tags: tags
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
    idleTimeoutInMinutes: 4
  }
}

resource bastionHost 'Microsoft.Network/bastionHosts@2022-07-01' = {
  name: bastionName
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    scaleUnits: 2
    ipConfigurations: [
      {
        name: 'bastionHostIpConfiguration'
        properties: {
          subnet: {
            id: azureBastionSubnetId
          }
          publicIPAddress: {
            id: bastionPublicIp.id
          }
        }
      }
    ]
  }
}

output bastionHostId string = bastionHost.id
output publicIpAddressId string = bastionPublicIp.id
