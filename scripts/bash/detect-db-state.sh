#!/bin/bash
set -euo pipefail

log() {
    printf '%s\n' "$*" >&2
}

get_setting() {
    local name="$1"
    local appsetting_name="APPSETTING_${name}"

    if printenv "$name" >/dev/null 2>&1; then
        printenv "$name"
    elif printenv "$appsetting_name" >/dev/null 2>&1; then
        printenv "$appsetting_name"
    fi

    return 0
}

require_setting() {
    local name="$1"
    local value

    value="$(get_setting "$name")"

    if [ -z "$value" ]; then
        log "ERROR: Required REDCap setting '$name' is empty."
        exit 1
    fi

    printf '%s' "$value"
}

db_host="$(require_setting DBHostName)"
db_name="$(require_setting DBName)"
db_user="$(require_setting DBUserName)"
db_password="$(require_setting DBPassword)"

if [[ ! "$db_name" =~ ^[A-Za-z0-9_]+$ ]]; then
    log "ERROR: DBName contains unsupported characters."
    exit 1
fi

mysql_command=(
    /usr/bin/mysql
    "-u${db_user}"
    "-h${db_host}"
    "-p${db_password}"
    --ssl-mode=VERIFY_CA
    --ssl-ca=/etc/ssl/certs/ca-certificates.crt
    --batch
    --skip-column-names
)

# Verify MySQL connectivity, authentication, and TLS independently
# of the REDCap database or schema.
if ! "${mysql_command[@]}" \
    --execute "SELECT 1;" \
    >/dev/null 2>&1; then
    printf '%s\n' "CONNECTION_FAILED"
    exit 10
fi

# Verify that the configured database exists and is accessible.
if ! "${mysql_command[@]}" \
    --execute "USE \`${db_name}\`; SELECT 1;" \
    >/dev/null 2>&1; then
    printf '%s\n' "DATABASE_UNAVAILABLE"
    exit 11
fi

# Count base tables without modifying the database.
table_count="$(
    "${mysql_command[@]}" \
        --execute "
            SELECT COUNT(*)
            FROM information_schema.tables
            WHERE table_schema = '${db_name}'
              AND table_type = 'BASE TABLE';
        "
)"

if [[ ! "$table_count" =~ ^[0-9]+$ ]]; then
    log "ERROR: Could not determine database table count."
    exit 12
fi

# A database with no base tables is eligible for the future
# controlled clean-install bootstrap process.
if [ "$table_count" -eq 0 ]; then
    printf '%s\n' "EMPTY"
    exit 0
fi

# A nonempty database is considered an existing REDCap database
# only when the REDCap configuration table exists.
redcap_config_count="$(
    "${mysql_command[@]}" \
        --execute "
            SELECT COUNT(*)
            FROM information_schema.tables
            WHERE table_schema = '${db_name}'
              AND table_name = 'redcap_config'
              AND table_type = 'BASE TABLE';
        "
)"

if [ "$redcap_config_count" = "1" ]; then
    redcap_version="$(
        "${mysql_command[@]}" \
            --database="$db_name" \
            --execute "
                SELECT value
                FROM redcap_config
                WHERE field_name = 'redcap_version'
                LIMIT 1;
            "
    )"

    if [ -n "$redcap_version" ]; then
        printf '%s\n' "REDCAP"
        exit 0
    fi

    log "REDCap configuration table exists, but redcap_version is not populated."
fi

# Never treat an unknown nonempty database as safe for automatic
# REDCap schema installation.
printf '%s\n' "PARTIAL"
exit 20