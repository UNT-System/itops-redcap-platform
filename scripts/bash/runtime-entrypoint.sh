#!/bin/bash
set -euo pipefail

startup_script='/home/site/repository/scripts/bash/startup.sh'
bootstrap_script='/home/site/repository/scripts/bash/bootstrap-db.sh'
install_script='/home/site/repository/scripts/bash/install.sh'

php_pid=''

stop_php() {
    if [ -n "$php_pid" ] && kill -0 "$php_pid" 2>/dev/null; then
        kill -TERM "$php_pid" 2>/dev/null || true
        wait "$php_pid" 2>/dev/null || true
    fi
}

trap stop_php EXIT INT TERM

bash "$startup_script"

echo 'Starting PHP-FPM for REDCap runtime and database bootstrap.'

php-fpm -F &
php_pid=$!

# Give immediate process failures a chance to surface.
sleep 2

if ! kill -0 "$php_pid" 2>/dev/null; then
    echo 'ERROR: PHP-FPM exited before REDCap bootstrap could begin.'
    wait "$php_pid"
    exit 1
fi

bash "$bootstrap_script"

# install.sh is valid only after bootstrap-db.sh has established REDCAP.
bash "$install_script"

echo 'REDCap runtime bootstrap and environment configuration completed.'

environment_ready_marker='/home/site/.redcap-environment-ready'

{
    printf 'version=%s\n' "${APPSETTING_zipVersion}"
    printf 'sha256=%s\n' "${APPSETTING_redcapAppZipSha256}"
    printf 'completed=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
} > "${environment_ready_marker}.tmp"

mv -f \
    "${environment_ready_marker}.tmp" \
    "$environment_ready_marker"

echo 'REDCap environment readiness marker created.'

wait "$php_pid"
