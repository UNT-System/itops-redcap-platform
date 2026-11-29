#!/bin/bash
set -euo pipefail

echo "Custom container startup"

####################################################################################
# Install required packages in container
####################################################################################

apt-get update -qq && apt-get install cron sendmail unzip -yqq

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
(crontab -l 2>/dev/null; echo "* * * * * /usr/local/bin/php /home/site/wwwroot/cron.php > /dev/null") | crontab
