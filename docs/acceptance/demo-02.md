# DEMO-02 acceptance record

Date: 2026-12-05
Environment: DEMO, sequence 2 (subscription: UNT System REDCap NonProd)
Branch: feature/unts-demo-v3-redcap-17.5
Validated commit: 4aeaded
Tag: demo-v3-clean-build-validated
Deployment: redcap-demo-20261205T135120Z-final (completed with -ResumePostProvision)
Parameter file: main-unts-redcap-demo-02.bicepparam

## Platform baseline
- REDCap 17.5.11 (approved artifact and SHA-256 unchanged)
- PHP 8.5.13
- MySQL 8.4.11
- Artifact retrieved from private storage with managed identity (no SAS)

## Results
| Check | Result |
|---|---|
| Clean build: EMPTY, then vendor bootstrap, then REDCAP | Pass |
| Bootstrap, DB-bootstrap and environment markers present | Pass |
| ACS configured only after the environment marker | Pass |
| Restart safety: REDCAP detected, vendor bootstrap skipped (multiple restarts) | Pass |
| Table authentication and administrator account | Pass |
| Break-glass administrator account | Pass |
| ACS email, sent and received | Pass |
| Blob: create project, upload and retrieve file | Pass |
| Cron | Pass |
| Version redirect (302 to current version) | Pass |
| MySQL 8.4 and backup settings | Pass |
| Entra login | Pass |
| Log Analytics and Application Insights | Connected, no data yet |

## Defects found and fixed during this build
1. The controller waited on a marker written before database bootstrap finished, so ACS post-provisioning restarted the app mid-install. It now waits for .redcap-environment-ready.
2. detect-db-state.sh treated any database containing redcap_config as REDCAP. It now requires a populated redcap_version; otherwise it reports PARTIAL.
3. Kudu validation now covers the full startup chain (.deployment).
4. Readiness wait raised from 1800 to 3600 seconds (clean materialization takes about 30 minutes).
5. MySQL 8.4 added to the allowed versions.

## Known open items
- Temporary /32 access-restriction rules are live. Replace them with the approved network design before any user access.
- New builds start with authentication disabled. Needs a designed bootstrap: create users, grant admin, enable table authentication, then send password links.
- deploy.ps1 treats a successful source sync as proof of deployment. It should verify Kudu's active commit.
- The container exits with code 127 shortly after first start on clean builds. Cause unconfirmed (appCommandLine / prerequisiteCommand in webapp.bicep).
- DEMO-01 was retired and deleted.
