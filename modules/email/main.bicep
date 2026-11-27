targetScope = 'resourceGroup'

param communicationServiceName string
param emailServiceName string

@description('ACS data location. Communication Services and Email Communication Services must use the same geography.')
param dataLocation string = 'United States'

@description('Sender username provisioned on the Azure-managed email domain.')
param senderUsername string = 'DoNotReply'

@description('Display name associated with the sender username.')
param senderDisplayName string = 'DoNotReply'

param tags object

resource emailService 'Microsoft.Communication/emailServices@2023-04-01' = {
  name: emailServiceName
  location: 'global'
  tags: tags
  properties: {
    dataLocation: dataLocation
  }
}

resource azureManagedDomain 'Microsoft.Communication/emailServices/domains@2023-04-01' = {
  parent: emailService
  name: 'AzureManagedDomain'
  location: 'global'
  properties: {
    domainManagement: 'AzureManaged'
    userEngagementTracking: 'Disabled'
  }
}

resource sender 'Microsoft.Communication/emailServices/domains/senderUsernames@2023-04-01' = {
  parent: azureManagedDomain
  name: senderUsername
  properties: {
    username: senderUsername
    displayName: senderDisplayName
  }
}

resource communicationService 'Microsoft.Communication/communicationServices@2023-04-01' = {
  name: communicationServiceName
  location: 'global'
  tags: tags
  properties: {
    dataLocation: dataLocation
    linkedDomains: [
      azureManagedDomain.id
    ]
  }
}

output communicationServiceId string = communicationService.id
output communicationServiceName string = communicationService.name
output emailServiceId string = emailService.id
output emailServiceName string = emailService.name
output emailDomainId string = azureManagedDomain.id
output senderUsername string = sender.name
@secure()
output primaryKey string = communicationService.listKeys().primaryKey
