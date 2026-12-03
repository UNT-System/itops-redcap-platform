#!/bin/bash
set -euo pipefail

log() {
    printf '%s\n' "$*"
}

detector='/home/site/repository/scripts/bash/detect-db-state.sh'
installer_base='http://127.0.0.1:8080'
version="${APPSETTING_zipVersion:-}"
bootstrap_marker='/home/site/.redcap-db-bootstrap-ready'
response_file='/tmp/redcap-install-response.txt'

cleanup() {
    rm -f "$response_file"
}

trap cleanup EXIT

if [ -z "$version" ] || ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    log 'ERROR: APPSETTING_zipVersion is missing or invalid.'
    exit 1
fi

if [ ! -x "$detector" ]; then
    log "ERROR: Database-state detector is unavailable: $detector"
    exit 1
fi

detector_rc=0
state="$(bash "$detector")" || detector_rc=$?

log "Initial REDCap database state: $state"
log "Initial database detector exit code: $detector_rc"

case "$state" in
    REDCAP)
        if [ "$detector_rc" -ne 0 ]; then
            log "ERROR: Detector returned REDCAP with unexpected exit code $detector_rc."
            exit 22
        fi

        log 'Existing REDCap database detected; clean initialization is not required.'
        exit 0
        ;;

    EMPTY)
        if [ "$detector_rc" -ne 0 ]; then
            log "ERROR: Detector returned EMPTY with unexpected exit code $detector_rc."
            exit 22
        fi

        log 'Empty REDCap database detected; beginning controlled vendor bootstrap.'
        ;;

    PARTIAL)
        log "ERROR: Partial REDCap schema detected. Detector exit code: $detector_rc."
        exit 20
        ;;

    CONNECTION_FAILED|DATABASE_UNAVAILABLE)
        log "ERROR: Database state is $state with detector exit code $detector_rc. Refusing clean initialization."
        exit 21
        ;;

    *)
        log "ERROR: Unexpected database state '$state' with detector exit code $detector_rc."
        exit 22
        ;;
esac

installer_url="${installer_base}/redcap_v${version}/install.php?auto=1"

log 'Waiting for REDCap PHP installer readiness.'

installer_ready=false
for attempt in $(seq 1 24); do
    http_code="$(
        curl -sS \
            --max-time 10 \
            --output /dev/null \
            --write-out '%{http_code}' \
            "${installer_base}/redcap_v${version}/install.php?sql=1" ||
        true
    )"

    if [ "$http_code" = '200' ]; then
        installer_ready=true
        break
    fi

    log "Waiting for PHP installer readiness (attempt ${attempt}/24, HTTP=${http_code:-000})"
    sleep 5
done

if [ "$installer_ready" != true ]; then
    log 'ERROR: REDCap PHP installer did not become ready within 120 seconds.'
    exit 30
fi

rm -f "$response_file"

http_code="$(
    curl -sS \
        --max-time 600 \
        --output "$response_file" \
        --write-out '%{http_code}' \
        "$installer_url"
)"

if [ "$http_code" != '200' ]; then
    log "ERROR: REDCap vendor installer returned HTTP $http_code."
    exit 31
fi

installer_response="$(tr -d '\r\n' < "$response_file")"

if [ "$installer_response" != 'Install completed!' ]; then
    log 'ERROR: REDCap vendor installer did not return the expected completion response.'
    exit 32
fi

post_detector_rc=0
post_state="$(bash "$detector")" || post_detector_rc=$?

log "Post-install REDCap database state: $post_state"
log "Post-install database detector exit code: $post_detector_rc"

if [ "$post_state" != 'REDCAP' ] || [ "$post_detector_rc" -ne 0 ]; then
    log "ERROR: Database did not transition from EMPTY to REDCAP; state=$post_state, detector_rc=$post_detector_rc."
    exit 33
fi

installed_version="$(
    /usr/bin/mysql \
        "-u${DBUserName}" \
        "-h${DBHostName}" \
        "-p${DBPassword}" \
        --ssl-mode=VERIFY_CA \
        --ssl-ca=/etc/ssl/certs/ca-certificates.crt \
        --batch \
        --skip-column-names \
        --database="$DBName" \
        --execute="
SELECT value
FROM redcap_config
WHERE field_name = 'redcap_version';
"
)"

if [ "$installed_version" != "$version" ]; then
    log "ERROR: Installed REDCap database version '$installed_version' does not match expected '$version'."
    exit 34
fi

{
    printf 'version=%s\n' "$version"
    printf 'completed=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
} > "$bootstrap_marker"

chmod 0644 "$bootstrap_marker"

log "REDCap clean database bootstrap completed successfully for version $version."