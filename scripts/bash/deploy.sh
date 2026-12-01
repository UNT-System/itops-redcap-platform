#!/bin/bash
set -eo pipefail

# Copyright (c) Microsoft Corporation
# All rights reserved.
#
# MIT License

####################################################################################
#
# Timestamp for log file
#
####################################################################################

stamp=$(date +%Y-%m-%d-%H-%M)

deploy_log="/home/site/log-$stamp.txt"

trap 'rc=$?; echo "ERROR: deploy.sh failed near line $LINENO with exit code $rc" | tee -a "${deploy_log:-/home/site/log-deploy-unknown.txt}"; exit "$rc"' ERR

####################################################################################
#
# Create directory for REDCap PHP configuration
#
####################################################################################

mkdir -p /home/site/ini

####################################################################################
#
# Download REDCap zip file and unzip to wwwroot
# If zip file path exists just download it; otherwise
# make a call # to REDCap community site and download it
#
####################################################################################

redcapZipPath="/tmp/redcap.zip"

cd /tmp
if [ -z "$APPSETTING_redcapAppZip" ]; then
  echo "Downloading REDCap zip file from REDCap Community site" >> /home/site/log-$stamp.txt

  if [ -z "$APPSETTING_redcapCommunityUsername" ]; then
    echo "Missing REDCap Community site username." >> /home/site/log-$stamp.txt
    exit 1
  fi

  if [ -z "$APPSETTING_redcapCommunityPassword" ]; then
    echo "Missing REDCap Community site password." >> /home/site/log-$stamp.txt
    exit 1
  fi

  if [ -z "$APPSETTING_zipVersion" ]; then
    echo "ERROR: Explicit REDCap version is required for REDCap Community acquisition." >> "/home/site/log-$stamp.txt"
    exit 1
  fi

  wget --method=post -O "$redcapZipPath" -q --body-data="username=$APPSETTING_redcapCommunityUsername&password=$APPSETTING_redcapCommunityPassword&version=$APPSETTING_zipVersion&install=1" --header=Content-Type:application/x-www-form-urlencoded https://redcap.vumc.org/plugins/redcap_consortium/versions.php

  # check to see if the redcap.zip file contains the word error
  if [ -z "$(grep -i error redcap.zip)" ]; then
    echo "Downloaded REDCap zip file" >> /home/site/log-$stamp.txt
  else
    echo $(cat redcap.zip) >> /home/site/log-$stamp.txt
    exit 1
  fi

else
    echo "Downloading REDCap zip file from storage using managed identity" >> "/home/site/log-$stamp.txt"

    if [ -z "${IDENTITY_ENDPOINT:-}" ]; then
        echo "ERROR: App Service managed identity endpoint is unavailable." >> "/home/site/log-$stamp.txt"
        exit 1
    fi

    if [ -z "${IDENTITY_HEADER:-}" ]; then
        echo "ERROR: App Service managed identity header is unavailable." >> "/home/site/log-$stamp.txt"
        exit 1
    fi

    if [ -z "${AZURE_CLIENT_ID:-}" ]; then
        echo "ERROR: AZURE_CLIENT_ID is required for REDCap artifact retrieval." >> "/home/site/log-$stamp.txt"
        exit 1
    fi

    tokenResponse="$(
        curl --fail --silent --show-error \
            -H "X-IDENTITY-HEADER: $IDENTITY_HEADER" \
            "${IDENTITY_ENDPOINT}?resource=https%3A%2F%2Fstorage.azure.com%2F&api-version=2019-08-01&client_id=${AZURE_CLIENT_ID}"
    )" || {
        echo "ERROR: Failed to acquire Azure Storage access token using managed identity." >> "/home/site/log-$stamp.txt"
        exit 1
    }

    accessToken="$(
        printf '%s' "$tokenResponse" |
            php -r '
                $response = json_decode(stream_get_contents(STDIN), true);
                if (!is_array($response) || empty($response["access_token"])) {
                    exit(1);
                }
                echo $response["access_token"];
            '
    )" || {
    unset tokenResponse
    echo "ERROR: Managed identity token response did not contain an access token." >> "/home/site/log-$stamp.txt"
    exit 1
    }

    unset tokenResponse

    if ! curl --fail --silent --show-error \
        -H "Authorization: Bearer $accessToken" \
        -H "x-ms-version: 2023-11-03" \
        -o "$redcapZipPath" \
        "$APPSETTING_redcapAppZip" \
        >> "/home/site/log-$stamp.txt" 2>&1; then
        unset accessToken
        echo "ERROR: Failed to download the configured REDCap ZIP artifact." >> "/home/site/log-$stamp.txt"
        exit 1
      fi

      unset accessToken
  fi

if [ ! -s "$redcapZipPath" ]; then
  echo "ERROR: REDCap ZIP was not downloaded or is empty." >> "/home/site/log-$stamp.txt"
  exit 1
fi

echo "Downloaded REDCap ZIP size: $(stat -c%s "$redcapZipPath") bytes" >> "/home/site/log-$stamp.txt"

if ! unzip -tq "$redcapZipPath" >/dev/null; then
  echo "ERROR: Downloaded REDCap artifact is not a valid ZIP file." >> "/home/site/log-$stamp.txt"
  exit 1
fi

if [ -n "$APPSETTING_redcapAppZip" ]; then
  if [ -z "$APPSETTING_redcapAppZipSha256" ]; then
    echo "ERROR: redcapAppZipSha256 is required when deploying a configured REDCap ZIP artifact." >> "/home/site/log-$stamp.txt"
    exit 1
  fi

  actualRedcapZipSha256="$(sha256sum "$redcapZipPath" | awk '{print $1}')"
  expectedRedcapZipSha256="$(printf '%s' "$APPSETTING_redcapAppZipSha256" | tr '[:upper:]' '[:lower:]')"

  if [ "$actualRedcapZipSha256" != "$expectedRedcapZipSha256" ]; then
    echo "ERROR: REDCap ZIP SHA-256 verification failed." >> "/home/site/log-$stamp.txt"
    exit 1
  fi

  echo "REDCap ZIP SHA-256 verification passed." >> "/home/site/log-$stamp.txt"
fi

echo "Unzipping redcap.zip" >> "$deploy_log"

runtime_ready_marker='/home/site/.redcap-runtime-ready'
staging_root='/tmp/wwwroot'
staged_redcap_root="${staging_root}/redcap"
target_version_directory="redcap_v${APPSETTING_zipVersion}"

rm -f "$runtime_ready_marker"
rm -rf "$staging_root"
mkdir -p "$staging_root"

unzip -oq "$redcapZipPath" -d "$staging_root"

if [ ! -d "$staged_redcap_root" ]; then
 echo "ERROR: REDCap artifact does not contain the expected redcap root directory." >> "$deploy_log"
 exit 1
fi

if [ ! -d "${staged_redcap_root}/${target_version_directory}" ]; then
 echo "ERROR: REDCap artifact does not contain expected version directory ${target_version_directory}." >> "$deploy_log"
 exit 1
fi

mkdir -p /home/site/wwwroot

existing_redcap_install=false

existing_redcap_salt=''

if [ -f /home/site/wwwroot/database.php ]; then
 existing_redcap_salt="$(
  sed -n "s/^[[:space:]]*\\\$salt[[:space:]]*=[[:space:]]*'\([^']*\)';.*/\1/p" \
   /home/site/wwwroot/database.php |
   head -n 1
 )"
fi

if [ -f /home/site/wwwroot/database.php ] &&
 [ -f /home/site/wwwroot/redcap_connect.php ] &&
 find /home/site/wwwroot \
     -maxdepth 1 \
     -type d \
     -name 'redcap_v*' \
     -print -quit |
     grep -q .; then
 existing_redcap_install=true
fi

if [ "$existing_redcap_install" = true ]; then
 echo "Existing REDCap installation detected; preserving installed version directories during release staging." >> "$deploy_log"

 cp -a "${staged_redcap_root}/." /home/site/wwwroot/
else
 echo "No existing REDCap installation detected; performing clean runtime materialization." >> "$deploy_log"

 find /home/site/wwwroot \
     -mindepth 1 \
     -maxdepth 1 \
     -exec rm -rf -- {} +

 cp -a "${staged_redcap_root}/." /home/site/wwwroot/
fi

if [ ! -d "/home/site/wwwroot/${target_version_directory}" ]; then
 echo "ERROR: Target REDCap version directory was not materialized." >> "$deploy_log"
 exit 1
fi

echo "REDCap release ${APPSETTING_zipVersion} materialized successfully." >> "$deploy_log"

rm -rf "$staging_root"
rm -f "$redcapZipPath"

####################################################################################
#
# Update database connection info in database.php
#
####################################################################################

echo "Updating database connection info in database.php" >> /home/site/log-$stamp.txt

cd /home/site/wwwroot

dbSslCaPath='/etc/ssl/certs/ca-certificates.crt'

if [ ! -s "$dbSslCaPath" ]; then
    echo "ERROR: System CA bundle not found or empty at $dbSslCaPath" | tee -a "/home/site/log-$stamp.txt"
    exit 1
fi

echo "Using system CA bundle at $dbSslCaPath" >> "/home/site/log-$stamp.txt"

sed -i "s|hostname[[:space:]]*= '';|hostname = getenv('DBHostName');|" database.php
sed -i "s|db[[:space:]]*= '';|db = getenv('DBName');|" database.php
sed -i "s|username[[:space:]]*= '';|username = getenv('DBUserName');|" database.php
sed -i "s|password[[:space:]]*= '';|password = getenv('DBPassword');|" database.php
sed -i "s|db_ssl_ca[[:space:]]*= '';|db_ssl_ca = getenv('DBSslCa');|" database.php

sed -i "s/db_ssl_verify_server_cert = false;/db_ssl_verify_server_cert = true;/" database.php

if [ "$existing_redcap_install" = true ]; then
 if [ -z "$existing_redcap_salt" ]; then
  echo "ERROR: Existing REDCap installation detected but its application salt could not be preserved." >> "$deploy_log"
  exit 1
 fi

 salt_value="$existing_redcap_salt"
 echo "Preserving existing REDCap application salt during release staging." >> "$deploy_log"
else
 salt_value="$(printf '%s' "$RANDOM-$(date +%s%N)" | sha256sum | head -c 32)"
 echo "Generated REDCap application salt for clean installation." >> "$deploy_log"
fi

sed -i "s|\$salt = '';|\$salt = '$salt_value';|" database.php

unset salt_value
unset existing_redcap_salt

if ! grep -Fq "getenv('DBHostName')" database.php ||
   ! grep -Fq "getenv('DBName')" database.php ||
   ! grep -Fq "getenv('DBUserName')" database.php ||
   ! grep -Fq "getenv('DBPassword')" database.php ||
   ! grep -Fq "getenv('DBSslCa')" database.php; then
    echo "ERROR: database.php environment-variable configuration validation failed." |
        tee -a "$deploy_log"
    exit 1
fi

if grep -Fq '$salt = '\'\'';' database.php; then
    echo "ERROR: database.php salt configuration validation failed." |
        tee -a "$deploy_log"
    exit 1
fi

echo "database.php environment-variable configuration validated." >> "$deploy_log"


####################################################################################
#
# Configure REDCap recommended settings
#
####################################################################################

echo "Configuring REDCap recommended settings" >> /home/site/log-$stamp.txt

sed -i "s|SMTP[[:space:]]*= ''|SMTP = '$APPSETTING_smtpFQDN'|" /home/site/repository/Files/settings.ini
sed -i "s|smtp_port[[:space:]]*= |smtp_port = $APPSETTING_smtpPort|" /home/site/repository/Files/settings.ini
sed -i "s|sendmail_from[[:space:]]*= ''|sendmail_from = '$APPSETTING_fromEmailAddress'|" /home/site/repository/Files/settings.ini
sed -i "s|sendmail_path[[:space:]]*= ''|sendmail_path = '/usr/sbin/sendmail -t -i'|" /home/site/repository/Files/settings.ini

cp /home/site/repository/Files/settings.ini /home/site/ini/redcap.ini

####################################################################################
#
# For better security, it is recommended that you enable the
# session.cookie_secure option in your web server's PHP.INI file
#
####################################################################################

echo "For better security, it is recommended that you enable the session.cookie_secure option in your web server's PHP.INI file" >> /home/site/log-$stamp.txt
echo "session.cookie_secure = On" >> /home/site/ini/redcap.ini

####################################################################################
#
# Copy postbuild.sh to PostDeploymentActions for execution after deployment
#
####################################################################################

mkdir -p /home/site/deployments/tools/PostDeploymentActions
cp /home/site/repository/scripts/bash/postbuild.sh /home/site/deployments/tools/PostDeploymentActions/postbuild.sh

runtime_ready_marker='/home/site/.redcap-runtime-ready'

if [ -z "${APPSETTING_zipVersion:-}" ] ||
   [ -z "${APPSETTING_redcapAppZipSha256:-}" ]; then
    echo "ERROR: Cannot mark REDCap runtime ready without version and SHA-256." >> "$deploy_log"
    exit 1
fi

{
    printf 'version=%s\n' "$APPSETTING_zipVersion"
    printf 'sha256=%s\n' "$APPSETTING_redcapAppZipSha256"
    printf 'completed=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "${runtime_ready_marker}.tmp"

mv -f \
    "${runtime_ready_marker}.tmp" \
    "$runtime_ready_marker"

echo "REDCap runtime readiness marker created." >> "$deploy_log"
