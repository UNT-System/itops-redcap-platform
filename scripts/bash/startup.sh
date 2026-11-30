#!/bin/bash
set -euo pipefail

echo "Custom container startup"

####################################################################################
# Install required packages in container
####################################################################################

apt-get update -qq && apt-get install cron sendmail unzip -yqq

####################################################################################
# Install REDCap in the App Service runtime container when application content
# has not yet been materialized.
####################################################################################

database_php='/home/site/wwwroot/database.php'
runtime_ready_marker='/home/site/.redcap-runtime-ready'

runtime_marker_matches=false

if [ -f "$runtime_ready_marker" ]; then
    marker_version="$(sed -n 's/^version=//p' "$runtime_ready_marker")"
    marker_sha256="$(sed -n 's/^sha256=//p' "$runtime_ready_marker")"

    expected_version="${APPSETTING_zipVersion:-}"
    expected_sha256="$(printf '%s' "${APPSETTING_redcapAppZipSha256:-}" | tr '[:upper:]' '[:lower:]')"
    marker_sha256="$(printf '%s' "$marker_sha256" | tr '[:upper:]' '[:lower:]')"

    if [ -n "$expected_version" ] &&
       [ -n "$expected_sha256" ] &&
       [ "$marker_version" = "$expected_version" ] &&
       [ "$marker_sha256" = "$expected_sha256" ]; then
        runtime_marker_matches=true
    fi
fi

if [ ! -f "$database_php" ] ||
   ! grep -Fq "getenv('DBHostName')" "$database_php" ||
   ! grep -Fq "getenv('DBName')" "$database_php" ||
   ! grep -Fq "getenv('DBUserName')" "$database_php" ||
   ! grep -Fq "getenv('DBPassword')" "$database_php" ||
    [ "$runtime_marker_matches" != true ]; then
    echo "REDCap application content is absent or incomplete; installing in the App Service runtime container."
    bash /home/site/repository/scripts/bash/deploy.sh
fi


####################################################################################
# Configure REDCap cronjob to run every minute
####################################################################################

# Export database connection environment variables to /etc/environment so cron can use them.
echo "DBHostName=$DBHostName" > /etc/environment
echo "DBName=$DBName" >> /etc/environment
echo "DBUserName=$DBUserName" >> /etc/environment
echo "DBPassword=$DBPassword" >> /etc/environment
echo "DBSslCa=$DBSslCa" >> /etc/environment

sed -i "s|date.timezone=UTC|date.timezone=$WEBSITE_TIME_ZONE|" /usr/local/etc/php/conf.d/php.ini

# The deploy.ps1 post-provision step retrieves ACS fromSenderDomain, updates App
# Settings, and restarts the app. Re-running this idempotent configuration here
# closes that sequencing loop without guessing a sender domain.
if [ -f /home/site/repository/scripts/bash/install.sh ] && [ -f /home/site/wwwroot/database.php ]; then
    bash /home/site/repository/scripts/bash/install.sh
fi

service cron start
(
    crontab -l 2>/dev/null || true
    echo "* * * * * /usr/local/bin/php /home/site/wwwroot/cron.php > /dev/null"
) | sort -u | crontab -
