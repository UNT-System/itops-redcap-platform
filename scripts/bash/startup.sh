#!/bin/bash
set -euo pipefail

echo "Custom container startup"

####################################################################################
# Install required packages in container
####################################################################################

apt-get update -qq && apt-get install cron sendmail unzip default-mysql-client -yqq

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
# Install the vendor-provided REDCap version redirect handler.
####################################################################################

redcap_redirect_source='/home/site/repository/Files/redcap/redcap_redirect.php'
redcap_redirect_target='/home/site/wwwroot/redcap_redirect.php'
redcap_redirect_sha256='d46e8144a0a115430aa1a71063dbc41a3eeced6b5faeaa7e49bd2010b64a7abb'

if [ ! -f "$redcap_redirect_source" ]; then
 echo "ERROR: REDCap version redirect handler is missing from the repository."
 exit 1
fi

actual_redirect_sha256="$(
 sha256sum "$redcap_redirect_source" | awk '{print $1}'
)"

if [ "$actual_redirect_sha256" != "$redcap_redirect_sha256" ]; then
 echo "ERROR: REDCap version redirect handler SHA-256 verification failed."
 exit 1
fi

if [ ! -f "$redcap_redirect_target" ] ||
 [ "$(sha256sum "$redcap_redirect_target" | awk '{print $1}')" != "$redcap_redirect_sha256" ]; then
 echo "Installing verified REDCap version redirect handler."
 cp -f "$redcap_redirect_source" "$redcap_redirect_target"
fi

chmod 0644 "$redcap_redirect_target"

unset actual_redirect_sha256

####################################################################################
# Configure Nginx to route obsolete REDCap version URLs through REDCap's
# vendor-provided version redirect handler.
####################################################################################

nginx_config='/etc/nginx/sites-available/default'

if [ ! -f "$nginx_config" ]; then
 echo "ERROR: App Service Nginx server configuration was not found."
 exit 1
fi

python3 - "$nginx_config" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
lines = path.read_text().splitlines()

handler = "@redcap_missing_handler"
try_files = "try_files $uri $uri/ =404;"
error_page = "error_page 404 = @redcap_missing_handler;"

has_handler = any(handler in line for line in lines)
has_try_files = any(line.strip() == try_files for line in lines)
has_error_page = any(line.strip() == error_page for line in lines)

if has_handler or has_try_files or has_error_page:
    if has_handler and has_try_files and has_error_page:
        print("REDCap Nginx version redirect configuration already present.")
        raise SystemExit(0)

    raise SystemExit(
        "ERROR: Partial REDCap Nginx version redirect configuration detected."
    )

if not any(
    line.strip() == "fastcgi_intercept_errors on;"
    for line in lines
):
    raise SystemExit(
        "ERROR: Expected App Service fastcgi_intercept_errors setting is missing."
    )

starts = [
    i for i, line in enumerate(lines)
    if line.strip() == "location / {"
]

if len(starts) != 1:
    raise SystemExit(
        f"ERROR: Expected one App Service location / block; found {len(starts)}."
    )

start = starts[0]

end = None
for i in range(start + 1, len(lines)):
    if lines[i].strip() == "}":
        end = i
        break

if end != start + 2:
    raise SystemExit(
        "ERROR: Unexpected App Service location / structure; refusing to modify Nginx."
    )

lines.insert(end, " try_files $uri $uri/ =404;")
end += 1

redirect_config = [
    "",
    " # REDCap version redirect handler",
    " error_page 404 = @redcap_missing_handler;",
    "",
    " location @redcap_missing_handler {",
    "  if ($request_uri ~ ^/redcap_v) {",
    "   rewrite ^ /redcap_redirect.php last;",
    "  }",
    "  return 404;",
    " }",
]

lines[end + 1:end + 1] = redirect_config

path.write_text("\n".join(lines) + "\n")
print("REDCap Nginx version redirect configuration applied.")
PY

nginx -t

service nginx reload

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
