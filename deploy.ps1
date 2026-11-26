# PowerShell script to deploy the main.bicep template with parameter values

#Requires -Modules "Az"
#Requires -PSEdition Core

# Use these parameters to customize the deployment instead of modifying the default parameter values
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
    [switch]$GenerateSqlPassword
)

# Define common parameters for the New-AzDeployment cmdlet
[hashtable]$CmdLetParameters = @{
    Location     = $Location
    TemplateFile = './main.bicep'
}

# Convert the .bicepparam file to JSON to read values that will be used to construct the deployment name
$ParameterBaseName = [System.IO.Path]::GetFileNameWithoutExtension($TemplateParameterFile)
$JsonParamFile = Join-Path $env:TEMP "$ParameterBaseName.json"
Write-Verbose $JsonParamFile
az bicep build-params --file $TemplateParameterFile --outfile $JsonParamFile
if ($LASTEXITCODE -ne 0) {
    throw "Bicep parameter compilation failed with exit code $LASTEXITCODE."
}

<# HACK: 2023-09-14: At this time, .bicepparam cannot be combined with inline parameters,
which is needed to supply a new random database password. So we're using the JSON file here too. #>
$CmdLetParameters.Add('TemplateParameterFile', $JsonParamFile)

# Read the values from the parameters file, to use when generating the $DeploymentName value
$ParameterFileContents = (Get-Content $JsonParamFile | ConvertFrom-Json)
[string]$WorkloadName = $ParameterFileContents.parameters.workloadName.value
[string]$Environment = $ParameterFileContents.parameters.environment.value

# Validate MySQL credential behavior before changing Azure context.
if ($SqlPassword -and $GenerateSqlPassword) {
    throw "Specify either -SqlPassword or -GenerateSqlPassword, not both."
}

if ($GenerateSqlPassword -and $Environment -ne 'test') {
    throw "-GenerateSqlPassword is permitted only for TEST deployments."
}

if (-not $SqlPassword -and -not $GenerateSqlPassword) {
    throw "A MySQL administrator password is required. Supply -SqlPassword or, for a new TEST deployment only, specify -GenerateSqlPassword."
}

# Generate a unique name for the deployment.
[string]$DeploymentName = "$WorkloadName-$Environment-$(Get-Date -Format 'yyyyMMddTHHmmssZ' -AsUTC)"
$CmdLetParameters.Add('Name', $DeploymentName)

# Determine if a cloud context switch is required.
$AzContext = Get-AzContext

if (-not $AzContext) {
    throw "No Azure PowerShell context is available. Authenticate with Connect-AzAccount first."
}

if ($SubscriptionId -ne $AzContext.Subscription.Id) {
    Write-Verbose "Current subscription: '$($AzContext.Subscription.Id)'. Switching subscription."
    Select-AzSubscription -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null
}
else {
    Write-Verbose "Current Subscription: '$($AzContext.Subscription.Name)'. No switch needed."
}

# Generate a new MySQL administrator password only when explicitly requested for TEST.
if ($GenerateSqlPassword) {
    Import-Module .\scripts\PowerShell\Generate-Password.psm1

    try {
        $SqlPassword = New-RandomPassword 25
    }
    finally {
        Remove-Module Generate-Password -ErrorAction SilentlyContinue
    }
}

$CmdLetParameters.Add('sqlPassword', $SqlPassword)

# Execute the deployment
$DeploymentResult = New-AzDeployment @CmdLetParameters

# Evaluate the deployment results
if ($DeploymentResult.ProvisioningState -eq 'Succeeded') {
    Write-Host "Deployment succeeded."

    $DeploymentResult.Outputs | Format-Table -Property Key, @{Name = 'Value'; Expression = { $_.Value.Value } }
}
else {
    $DeploymentResult
}
