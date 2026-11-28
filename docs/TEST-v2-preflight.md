# REDCap TEST v2 preflight

This document captures the source-controlled boundary for the first clean TEST v2 build. TEST v2 is an integration test; custom ACS domain and DNS work is intentionally deferred to TEST v3.

The TEST parameter file targets `feature/unts-test-v2`. After importing this bundle, that branch must be reviewed and published to the configured UNT GitHub repository before deployment; this preparation does not push it.

## 1. Approved REDCap artifact

- Version: `17.0.0`
- Local filename: `redcap17.0.0.zip`
- Private blob path: `redcap-releases/17.0.0/redcap17.0.0.zip`
- SHA-256: `B117D838811B1799C3A145508F9E9A0755665503F2EB698833FD98E5F0ACA0BC`

`deploy.ps1` verifies the local ZIP before making an Azure change. For a private artifact deployment it performs two template passes:

1. deploy infrastructure with App Service source control disabled;
2. upload the approved ZIP using the authenticated operator identity;
3. redeploy with source control enabled so REDCap can retrieve the blob through its user-assigned managed identity.

Example for the authenticated workstation (run only after reviewing Azure What-If):

```powershell
./deploy.ps1 `
  -Location southcentralus `
  -TemplateParameterFile ./main-unts-redcap-test.bicepparam `
  -SubscriptionId <TEST-subscription-id> `
  -GenerateSqlPassword `
  -RedcapArtifactPath C:\approved\redcap17.0.0.zip
```

Use `-UseExistingRedcapArtifact` only when the exact blob path and SHA-256 have already been independently verified.

## 2. ACS and REDCap email bootstrap

Bicep creates the Azure-managed Email Communication Services domain and the ACS key remains a Key Vault reference. After the final template pass, `deploy.ps1` reads the live resources through ARM:

- ACS `hostName` or `endpoint` becomes REDCap `azure_comm_api_endpoint`;
- the Azure-managed domain's authoritative `properties.fromSenderDomain` is combined with `DoNotReply` for REDCap `from_email`;
- the existing Key Vault-backed `AzureCommApiKey` becomes REDCap `azure_comm_api_key`;
- REDCap `email_logging_enable_global` is set to `1`.

The bootstrap refuses to construct or guess an `azurecomm.net` domain. App Service is restarted after the settings update, and the idempotent startup script applies the four REDCap fields.

The TEST contact is explicitly configured as:

- display name: `UNT System REDCap TEST Administrator`
- support mailbox: `redcap@untsystem.edu`

## 3. Entra reconciliation boundary

TEST v2 must continue using the commissioned native REDCap Entra integration. This change set intentionally does **not** create a second app registration, enable App Service Authentication, switch to generic OIDC, rotate a client secret, or invent REDCap Control Center field names.

Before deployment, reconcile the existing Entra application with the hostname emitted as `webAppUrl` by Azure What-If/deployment:

1. retain the existing tenant, application/client ID, credential handling, and access-group model;
2. add the TEST callback/redirect URI required by the native REDCap integration for the emitted TEST hostname;
3. preserve the commissioned DEV redirect URI until TEST v2 is validated;
4. confirm that TEST users/groups are authorized without broadening access;
5. record any manual Control Center setting required by v2 as a TEST v3 source task.

The exact native REDCap callback path must come from the commissioned integration or the app registration request; do not substitute an App Service `/.auth/` callback.

## 4. Commissioning access

`main-unts-redcap-test.bicepparam` keeps the main public site allowlist empty and retains only the proven SCM/Kudu egress address `129.120.67.2/32`. Do not replace it with an assumed UNT `/24` or other broad range. Any additional address requires an authoritative VPN/network egress source and a separate reviewed parameter change.

## 5. Source validation and workstation gate

Run these checks before Azure What-If:

```powershell
git diff --check

Get-ChildItem ./scripts/bash -Filter *.sh | ForEach-Object {
  bash -n $_.FullName
  if ($LASTEXITCODE -ne 0) { throw "Bash syntax failed: $($_.FullName)" }
}

$parseErrors = @()
Get-ChildItem -Recurse -File -Include *.ps1,*.psm1 | ForEach-Object {
  $fileTokens = $null
  $fileErrors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile(
    $_.FullName,
    [ref]$fileTokens,
    [ref]$fileErrors
  )
  $parseErrors += $fileErrors
}
if ($parseErrors.Count -gt 0) { $parseErrors; throw 'PowerShell parser validation failed.' }

az bicep build-params --file ./main-unts-redcap-test.bicepparam --stdout
```

Existing BCP318 and BCP334 warnings are known technical debt for TEST v2. Any new Bicep error is a blocker. Azure What-If remains a workstation-only final gate and is not run by this source preparation.
