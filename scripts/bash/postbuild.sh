#!/bin/bash
set -euo pipefail

# Copyright (c) Microsoft Corporation
# All rights reserved.
#
# MIT License

echo "Hello from postbuild.sh"

####################################################################################
#
# Call the install.php file with the option to deploy the database schema.
# This runs synchronously and will take a few seconds to complete.
#
####################################################################################

curl --fail --silent --show-error "https://${WEBSITE_HOSTNAME}/install.php?auto=1"

echo -e "\nFinished running install.php"

####################################################################################
#
# Update additional configuration settings including
# user file uploading settings to Azure Blob Storage
# 
####################################################################################

bash /home/site/repository/scripts/bash/install.sh
