#!/bin/bash
set -euo pipefail

# Copyright (c) Microsoft Corporation
# All rights reserved.
# MIT License

echo "Hello from postbuild.sh"

####################################################################################
# Validate runtime shell scripts before Kudu accepts the source deployment.
# Kudu performs syntax validation only; database/runtime work remains in App Service.
####################################################################################

echo "Validating REDCap runtime shell scripts"

bash -n scripts/bash/deploy.sh
bash -n scripts/bash/startup.sh
bash -n scripts/bash/bootstrap-db.sh
bash -n scripts/bash/runtime-entrypoint.sh
bash -n scripts/bash/install.sh
bash -n scripts/bash/detect-db-state.sh

echo "REDCap runtime shell script validation succeeded."

####################################################################################
# Kudu source deployment validation only.
#
# REDCap application materialization and existing-installation configuration
# are handled by the App Service runtime startup workflow.
#
# Clean-install database schema initialization is handled by the App Service
# post-PHP-FPM bootstrap workflow and never by Kudu.
#
# Do not access or modify the REDCap database from the Kudu deployment
# execution context.
####################################################################################

echo "REDCap database bootstrap is managed by the App Service runtime."
echo "Kudu postbuild completed successfully."
