Set-StrictMode -Version Latest

function Invoke-AzJsonRestMethod {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('GET', 'POST', 'PUT')]
        [string]$Method,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter()]
        [string]$Payload
    )

    $parameters = @{
        Method      = $Method
        Path        = $Path
        ErrorAction = 'Stop'
    }

    if ($PSBoundParameters.ContainsKey('Payload')) {
        $parameters.Payload = $Payload
    }

    $response = Invoke-AzRestMethod @parameters
    if ([string]::IsNullOrWhiteSpace($response.Content)) {
        return $null
    }

    return $response.Content | ConvertFrom-Json -Depth 100
}

function Set-RedcapAcsBootstrap {
    <#
    .SYNOPSIS
    Retrieves authoritative ACS runtime values and applies them to the REDCap App Service.

    .DESCRIPTION
    The Azure-managed Email Communication Services domain generates fromSenderDomain.
    This function reads that service property directly through ARM instead of constructing
    a regional azurecomm.net domain. It preserves all existing App Service settings,
    adds the non-secret ACS endpoint and From address, and restarts the app so the
    idempotent REDCap database bootstrap can apply the settings.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SubscriptionId,

        [Parameter(Mandatory)]
        [string]$EmailResourceGroupName,

        [Parameter(Mandatory)]
        [string]$EmailServiceName,

        [Parameter(Mandatory)]
        [string]$CommunicationServiceName,

        [Parameter(Mandatory)]
        [string]$SenderUsername,

        [Parameter(Mandatory)]
        [string]$WebAppResourceGroupName,

        [Parameter(Mandatory)]
        [string]$WebAppName,

        [Parameter(Mandatory)]
        [string]$RedcapContactName,

        [Parameter(Mandatory)]
        [string]$RedcapContactEmail
    )

    $domainPath = "/subscriptions/$SubscriptionId/resourceGroups/$EmailResourceGroupName/providers/Microsoft.Communication/emailServices/$EmailServiceName/domains/AzureManagedDomain?api-version=2023-04-01"
    $fromSenderDomain = ''
    for ($attempt = 1; $attempt -le 12 -and [string]::IsNullOrWhiteSpace($fromSenderDomain); $attempt++) {
        $domain = Invoke-AzJsonRestMethod -Method GET -Path $domainPath
        $fromSenderDomain = [string]$domain.properties.fromSenderDomain
        if ([string]::IsNullOrWhiteSpace($fromSenderDomain) -and $attempt -lt 12) {
            Start-Sleep -Seconds 10
        }
    }

    if ([string]::IsNullOrWhiteSpace($fromSenderDomain)) {
        throw "Azure-managed ACS domain '$EmailServiceName/AzureManagedDomain' did not return properties.fromSenderDomain. Refusing to synthesize a sender domain."
    }

    if ($fromSenderDomain.Contains('@') -or $fromSenderDomain.Contains('/')) {
        throw "ACS returned an invalid fromSenderDomain value."
    }

    $communicationPath = "/subscriptions/$SubscriptionId/resourceGroups/$EmailResourceGroupName/providers/Microsoft.Communication/communicationServices/${CommunicationServiceName}?api-version=2023-04-01"
    $endpointValue = ''
    for ($attempt = 1; $attempt -le 12 -and [string]::IsNullOrWhiteSpace($endpointValue); $attempt++) {
        $communicationService = Invoke-AzJsonRestMethod -Method GET -Path $communicationPath
        $endpointValue = [string]$communicationService.properties.hostName
        if ([string]::IsNullOrWhiteSpace($endpointValue)) {
            $endpointValue = [string]$communicationService.properties.endpoint
        }
        if ([string]::IsNullOrWhiteSpace($endpointValue) -and $attempt -lt 12) {
            Start-Sleep -Seconds 10
        }
    }

    if ([string]::IsNullOrWhiteSpace($endpointValue)) {
        throw "ACS resource '$CommunicationServiceName' did not return an authoritative hostName or endpoint."
    }

    if ($endpointValue -match '^https://') {
        $apiEndpoint = $endpointValue.TrimEnd('/') + '/'
    }
    elseif ($endpointValue -match '^[A-Za-z0-9.-]+$') {
        $apiEndpoint = "https://$endpointValue/"
    }
    else {
        throw "ACS returned an invalid endpoint value."
    }

    $fromEmail = "$SenderUsername@$fromSenderDomain"
    $appSettingsPath = "/subscriptions/$SubscriptionId/resourceGroups/$WebAppResourceGroupName/providers/Microsoft.Web/sites/$WebAppName/config/appsettings"
    $currentSettingsResponse = Invoke-AzJsonRestMethod -Method POST -Path "${appSettingsPath}/list?api-version=2023-12-01"
    $appSettings = @{}

    if ($null -ne $currentSettingsResponse.properties) {
        foreach ($property in $currentSettingsResponse.properties.PSObject.Properties) {
            $appSettings[$property.Name] = [string]$property.Value
        }
    }

    # AzureCommApiKey remains the Key Vault reference provisioned by Bicep.
    $appSettings['AzureCommApiEndpoint'] = $apiEndpoint
    $appSettings['AzureCommFromEmail'] = $fromEmail
    $appSettings['RedcapContactName'] = $RedcapContactName
    $appSettings['RedcapContactEmail'] = $RedcapContactEmail

    $payload = @{ properties = $appSettings } | ConvertTo-Json -Depth 10 -Compress
    $null = Invoke-AzJsonRestMethod -Method PUT -Path "${appSettingsPath}?api-version=2023-12-01" -Payload $payload

    $restartPath = "/subscriptions/$SubscriptionId/resourceGroups/$WebAppResourceGroupName/providers/Microsoft.Web/sites/$WebAppName/restart?api-version=2023-12-01"
    $null = Invoke-AzJsonRestMethod -Method POST -Path $restartPath

    [pscustomobject]@{
        ApiEndpoint     = $apiEndpoint
        FromEmail       = $fromEmail
        FromSenderDomain = $fromSenderDomain
    }
}

Export-ModuleMember -Function Set-RedcapAcsBootstrap
