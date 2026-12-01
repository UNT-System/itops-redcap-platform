#!/bin/bash
set -euo pipefail

# Copyright (c) Microsoft Corporation
# All rights reserved.
# MIT License

echo "Hello from postbuild.sh"

####################################################################################
# Kudu source deployment validation only.
#
# REDCap application materialization and existing-installation configuration
# are handled by the App Service runtime startup workflow.
#
# Clean-install database schema initialization requires a separate
# post-PHP-FPM bootstrap step and is not implemented here.
#
# Do not access or modify the REDCap database from the Kudu deployment
# execution context.
####################################################################################

echo "REDCap database bootstrap is managed by the App Service runtime."
echo "Kudu postbuild completed successfully."
