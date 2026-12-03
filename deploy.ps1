# PowerShell script to deploy the main.bicep template with parameter values

#Requires -Modules "Az"
#Requires -PSEdition Core

[CmdletBinding()]
Param(
    [Parameter(Position = 1)]
    [string]$Location,

    [Parameter(Position = 2)]
    [string]$TemplateParameterFile = "./main-sample.bicepparam",

    [Parameter(Position = 3)]
    [string]$SubscriptionId,

    [Parameter()]
    [securestring]$SqlPassword,

    [Parameter()]
    [switch]$GenerateSqlPassword,

    [Parameter()]
    [string]$RedcapArtifactPath,

    [Parameter()]
    [switch]$UseExistingRedcapArtifact
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ParameterValue {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$ParameterFileContents,

        [Parameter(Mandatory)]
        [string]$Name
    )

    $parameter = $ParameterFileContents.parameters.PSObject.Properties[$Name]
    if ($null -eq $parameter) {
        return $null
    }

    return $parameter.Value.value
}

function Set-ParameterValue {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$ParameterFileContents,

        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Value
    )

    $ParameterFileContents.parameters | Add-Member -MemberType NoteProperty -Name $Name -Value ([pscustomobject]@{ value = $Value }) -Force
}

function Write-DeploymentParameterFile {
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$ParameterFileContents,

        [Parameter(Mandatory)]
        [bool]$EnableSourceControl,

        [Parameter(Mandatory)]
        [string]$Path
    )

    Set-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'enableAppServiceSourceControl' -Value $EnableSourceControl
    $ParameterFileContents | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $Path -Encoding utf8NoBOM
}

function Invoke-RedcapDeployment {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [string]$ParameterFile,

        [Parameter(Mandatory)]
        [securestring]$DatabasePassword
    )

    $parameters = @{
        Name                  = $Name
        Location              = $Location
        TemplateFile          = './main.bicep'
        TemplateParameterFile = $ParameterFile
        sqlPassword           = $DatabasePassword
    }

    $result = New-AzDeployment @parameters
    if ($result.ProvisioningState -ne 'Succeeded') {
        $result
        throw "Azure deployment '$Name' did not succeed."
    }

    return $result
}

function Get-DeploymentOutputValue {
    param(
        [Parameter(Mandatory)]
        [object]$DeploymentResult,

        [Parameter(Mandatory)]
        [string]$Name
    )

    $output = $DeploymentResult.Outputs[$Name]
    if ($null -eq $output -or $null -eq $output.Value) {
        throw "Deployment output '$Name' was not returned."
    }

    return [string]$output.Value

}
function Wait-RedcapRuntimeReady {
    param(
        [Parameter(Mandatory)]
        [string]$SubscriptionId,

        [Parameter(Mandatory)]
        [string]$ResourceGroupName,

        [Parameter(Mandatory)]
        [string]$WebAppName,

        [Parameter(Mandatory)]
        [string]$ExpectedVersion,

        [Parameter(Mandatory)]
        [string]$ExpectedSha256,

        [int]$TimeoutSeconds = 1800,

        [int]$PollSeconds = 15
    )

    $publishingPath = (
        "/subscriptions/$SubscriptionId" +
        "/resourceGroups/$ResourceGroupName" +
        "/providers/Microsoft.Web/sites/$WebAppName" +
        "/config/publishingcredentials/list" +
        "?api-version=2023-12-01"
    )

    $publishingResponse = Invoke-AzRestMethod `
        -Method POST `
        -Path $publishingPath

    if ($publishingResponse.StatusCode -notin @(200, 201)) {
        throw "Unable to retrieve App Service publishing credentials. HTTP $($publishingResponse.StatusCode)."
    }

    $publishing = $publishingResponse.Content |
        ConvertFrom-Json -Depth 20

    $publishingUser = $publishing.properties.publishingUserName
    $publishingPassword = $publishing.properties.publishingPassword

    if (
        [string]::IsNullOrWhiteSpace($publishingUser) -or
        [string]::IsNullOrWhiteSpace($publishingPassword)
    ) {
        throw "App Service publishing credentials were empty."
    }

    $credentialBytes = [Text.Encoding]::ASCII.GetBytes(
        "${publishingUser}:${publishingPassword}"
    )

    $basicToken = [Convert]::ToBase64String($credentialBytes)

    $headers = @{
        Authorization = "Basic $basicToken"
    }

    $readyUri = (
        "https://${WebAppName}.scm.azurewebsites.net" +
        "/api/vfs/site/.redcap-runtime-ready"
    )

    $expectedHash = $ExpectedSha256.ToLowerInvariant()
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

    $startedAt = Get-Date
    $nextProgressSeconds = 60

    Write-Host "Waiting for REDCap runtime readiness marker."

    while ((Get-Date) -lt $deadline) {
        try {
            $response = Invoke-WebRequest `
                -Uri $readyUri `
                -Headers $headers `
                -Method GET `
                -SkipHttpErrorCheck `
                -TimeoutSec 30

            if ($response.StatusCode -eq 200) {
                $marker = @{}

                foreach ($line in ($response.Content -split "`r?`n")) {
                    if ($line -match '^(?<key>[^=]+)=(?<value>.*)$') {
                        $marker[$Matches.key] = $Matches.value
                    }
                }

                $markerHash = [string]$marker.sha256

                if (
                    $marker.version -eq $ExpectedVersion -and
                    $markerHash.ToLowerInvariant() -eq $expectedHash
                ) {
                    Write-Host (
                        "REDCap runtime ready: version={0}, completed={1}" -f
                        $marker.version,
                        $marker.completed
                    )

                    return
                }

                Write-Host "REDCap readiness marker does not match the expected artifact yet."
            }
        }
        catch {
            Write-Verbose (
                "REDCap readiness check is not available yet: {0}" -f
                $_.Exception.Message
            )
        }
        $elapsedSeconds = ((Get-Date) - $startedAt).TotalSeconds
        
        if ($elapsedSeconds -ge $nextProgressSeconds) {
            Write-Host "Still waiting for REDCap runtime readiness marker: ${elapsedSeconds}/${TimeoutSeconds} seconds elapsed."
            $nextProgressSeconds += 60
        }

        Start-Sleep -Seconds $PollSeconds
    }

    throw "Timed out after $TimeoutSeconds seconds waiting for REDCap runtime readiness marker for '$WebAppName'. Inspect the App Service StartupLogs and /home/site/log-*.txt before retrying."
}

# Convert the .bicepparam file to JSON so it can be validated and safely adjusted for staged deployment.
$ParameterBaseName = [System.IO.Path]::GetFileNameWithoutExtension($TemplateParameterFile)
$CompiledParameterFile = Join-Path $env:TEMP "$ParameterBaseName.json"
az bicep build-params --file $TemplateParameterFile --outfile $CompiledParameterFile
if ($LASTEXITCODE -ne 0) {
    throw "Bicep parameter compilation failed with exit code $LASTEXITCODE."
}

$ParameterFileContents = Get-Content -LiteralPath $CompiledParameterFile -Raw | ConvertFrom-Json -Depth 100

if ([string]::IsNullOrWhiteSpace($Location)) {
    $Location = [string](Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'location')
}

if ([string]::IsNullOrWhiteSpace($Location)) {
    throw "Deployment location must be supplied with -Location or defined in the Bicep parameter file."
}

[string]$WorkloadName = Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'workloadName'
[string]$Environment = Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'environment'
[string]$ExpectedArtifactSha256 = Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'redcapZipSha256'
[string]$ArtifactBlobPath = Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'redcapArtifactBlobPath'
[string]$ConfiguredArtifactUrl = Get-ParameterValue -ParameterFileContents $ParameterFileContents -Name 'redcapZipUrl'

if ($SqlPassword -and $GenerateSqlPassword) {
    throw "Specify either -SqlPassword or -GenerateSqlPassword, not both."
}

if ($GenerateSqlPassword -and $Environment -ne 'test') {
    throw "-GenerateSqlPassword is permitted only for TEST deployments."
}

if (-not $SqlPassword -and -not $GenerateSqlPassword) {
    throw "A MySQL administrator password is required. Supply -SqlPassword or, for a new TEST deployment only, specify -GenerateSqlPassword."
}

if ($RedcapArtifactPath -and $UseExistingRedcapArtifact) {
    throw "Specify either -RedcapArtifactPath or -UseExistingRedcapArtifact, not both."
}

$usesPrivateArtifactPath = [string]::IsNullOrWhiteSpace($ConfiguredArtifactUrl) -and -not [string]::IsNullOrWhiteSpace($ArtifactBlobPath)
if ($usesPrivateArtifactPath -and -not $RedcapArtifactPath -and -not $UseExistingRedcapArtifact) {
    throw "The parameter file selects a private REDCap artifact. Supply -RedcapArtifactPath to stage it, or -UseExistingRedcapArtifact after independently verifying that the approved blob already exists."
}

if ($RedcapArtifactPath) {
    if (-not (Test-Path -LiteralPath $RedcapArtifactPath -PathType Leaf)) {
        throw "REDCap artifact '$RedcapArtifactPath' does not exist."
    }

    if ([string]::IsNullOrWhiteSpace($ArtifactBlobPath)) {
        throw "redcapArtifactBlobPath must be set when -RedcapArtifactPath is used."
    }

    if ([string]::IsNullOrWhiteSpace($ExpectedArtifactSha256)) {
        throw "redcapZipSha256 must be set when -RedcapArtifactPath is used."
    }

    $actualArtifactSha256 = (Get-FileHash -LiteralPath $RedcapArtifactPath -Algorithm SHA256).Hash
    if ($actualArtifactSha256 -ne $ExpectedArtifactSha256.ToUpperInvariant()) {
        throw "The local REDCap artifact SHA-256 does not match redcapZipSha256."
    }
}

$AzContext = Get-AzContext
if (-not $AzContext) {
    throw "No Azure PowerShell context is available. Authenticate with Connect-AzAccount first."
}

if ([string]::IsNullOrWhiteSpace($SubscriptionId)) {
    $SubscriptionId = $AzContext.Subscription.Id
}
elseif ($SubscriptionId -ne $AzContext.Subscription.Id) {
    Write-Verbose "Current subscription: '$($AzContext.Subscription.Id)'. Switching subscription."
    Select-AzSubscription -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null
}

if ($GenerateSqlPassword) {
    Import-Module ./scripts/PowerShell/Generate-Password.psm1 -Force
    try {
        $SqlPassword = New-RandomPassword 25
    }
    finally {
        Remove-Module Generate-Password -ErrorAction SilentlyContinue
    }
}

$DeploymentTimestamp = Get-Date -Format 'yyyyMMddTHHmmssZ' -AsUTC
$FinalParameterFile = Join-Path $env:TEMP "$ParameterBaseName-final-$DeploymentTimestamp.json"
$DeploymentResult = $null

if ($RedcapArtifactPath) {
    $InfrastructureParameterFile = Join-Path $env:TEMP "$ParameterBaseName-infrastructure-$DeploymentTimestamp.json"
    Write-DeploymentParameterFile -ParameterFileContents $ParameterFileContents -EnableSourceControl $false -Path $InfrastructureParameterFile

    Write-Host "Deploying TEST-v2 infrastructure without App Service source control so the approved private artifact can be staged."
    $InfrastructureResult = Invoke-RedcapDeployment -Name "$WorkloadName-$Environment-$DeploymentTimestamp-infra" -ParameterFile $InfrastructureParameterFile -DatabasePassword $SqlPassword

    $artifactStorageAccountName = Get-DeploymentOutputValue -DeploymentResult $InfrastructureResult -Name 'artifactStorageAccountName'
    $artifactContainerName = Get-DeploymentOutputValue -DeploymentResult $InfrastructureResult -Name 'artifactContainerName'
    $storageContext = New-AzStorageContext -StorageAccountName $artifactStorageAccountName -UseConnectedAccount

    $uploaded = $false
    for ($attempt = 1; $attempt -le 12 -and -not $uploaded; $attempt++) {
        try {
            Set-AzStorageBlobContent -Context $storageContext -Container $artifactContainerName -File $RedcapArtifactPath -Blob $ArtifactBlobPath -Force -ErrorAction Stop | Out-Null
            $uploaded = $true
        }
        catch {
            if ($attempt -eq 12) {
                throw
            }

            Write-Verbose "Artifact upload attempt $attempt failed while role assignment propagates. Retrying in 10 seconds."
            Start-Sleep -Seconds 10
        }
    }

    Write-Host "Approved REDCap artifact staged at $artifactContainerName/$ArtifactBlobPath."
}

Write-DeploymentParameterFile -ParameterFileContents $ParameterFileContents -EnableSourceControl $true -Path $FinalParameterFile
$DeploymentResult = Invoke-RedcapDeployment -Name "$WorkloadName-$Environment-$DeploymentTimestamp-final" -ParameterFile $FinalParameterFile -DatabasePassword $SqlPassword

$WebAppResourceGroupName = Get-DeploymentOutputValue `
    -DeploymentResult $DeploymentResult `
    -Name 'webAppResourceGroupName'

$WebAppName = Get-DeploymentOutputValue `
    -DeploymentResult $DeploymentResult `
    -Name 'webAppName'

Write-Host "Requesting App Service manual source synchronization for '$WebAppName'."

az webapp deployment source sync `
    --resource-group $WebAppResourceGroupName `
    --name $WebAppName `
    --subscription $SubscriptionId `
    --only-show-errors `
    --output none

if ($LASTEXITCODE -ne 0) {
    throw "App Service source synchronization failed with exit code $LASTEXITCODE."
}

Write-Host "App Service source synchronization request accepted."

$ExpectedRedcapVersion = Get-ParameterValue `
    -ParameterFileContents $ParameterFileContents `
    -Name 'redcapVersion'

$ExpectedRedcapSha256 = Get-ParameterValue `
    -ParameterFileContents $ParameterFileContents `
    -Name 'redcapZipSha256'

if ([string]::IsNullOrWhiteSpace($ExpectedRedcapVersion)) {
    throw "Expected REDCap version is unavailable for runtime readiness validation."
}

if ([string]::IsNullOrWhiteSpace($ExpectedRedcapSha256)) {
    throw "Expected REDCap artifact SHA-256 is unavailable for runtime readiness validation."
}

Wait-RedcapRuntimeReady `
    -SubscriptionId $SubscriptionId `
    -ResourceGroupName $WebAppResourceGroupName `
    -WebAppName $WebAppName `
    -ExpectedVersion $ExpectedRedcapVersion `
    -ExpectedSha256 $ExpectedRedcapSha256

Import-Module ./scripts/PowerShell/Set-RedcapAcsBootstrap.psm1 -Force
$acsBootstrap = Set-RedcapAcsBootstrap `
    -SubscriptionId $SubscriptionId `
    -EmailResourceGroupName (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'emailResourceGroupName') `
    -EmailServiceName (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'emailServiceName') `
    -CommunicationServiceName (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'communicationServiceName') `
    -SenderUsername (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'senderUsername') `
    -WebAppResourceGroupName $WebAppResourceGroupName `
    -WebAppName $WebAppName `
    -RedcapContactName (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'redcapContactName') `
    -RedcapContactEmail (Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'redcapContactEmail')

Write-Host "Deployment and REDCap ACS bootstrap succeeded."
Write-Host "ACS endpoint: $($acsBootstrap.ApiEndpoint)"
Write-Host "ACS From address: $($acsBootstrap.FromEmail)"
Write-Host "REDCap artifact URL: $(Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'redcapArtifactBlobUrl')"
Write-Host "Entra reconciliation host: $(Get-DeploymentOutputValue -DeploymentResult $DeploymentResult -Name 'webAppUrl')"
$DeploymentResult.Outputs | Format-Table -Property Key, @{Name = 'Value'; Expression = { $_.Value.Value } }
