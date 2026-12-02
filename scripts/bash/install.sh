#!/bin/bash
set -euo pipefail

# Copyright (c) Microsoft Corporation
# All rights reserved.
# MIT License

log() {
    printf '%s\n' "$*"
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

as_base64() {
    printf '%s' "$1" | base64 | tr -d '\r\n'
}

log "Applying idempotent REDCap database configuration"

db_host="$(require_setting DBHostName)"
db_name="$(require_setting DBName)"
db_user="$(require_setting DBUserName)"
db_password="$(require_setting DBPassword)"
storage_account="$(require_setting StorageAccount)"
storage_key="$(require_setting StorageKey)"
storage_container="$(require_setting StorageContainerName)"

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
)

config_ready=false
for attempt in $(seq 1 12); do
    if "${mysql_command[@]}" \
        --batch \
        --skip-column-names \
        --execute "SELECT 1 FROM \`${db_name}\`.redcap_config LIMIT 1;" \
        >/dev/null 2>&1; then
        config_ready=true
        break
    fi

    log "Waiting for REDCap configuration table (attempt ${attempt}/12)"
    sleep 5
done

if [ "$config_ready" != true ]; then
    mysql_error="$(
        "${mysql_command[@]}" \
            --batch \
            --skip-column-names \
            --execute "SELECT 1 FROM \`${db_name}\`.redcap_config LIMIT 1;" \
            2>&1 >/dev/null || true
    )"

    mysql_error="$(
        printf '%s\n' "$mysql_error" |
            sed -E 's/(-p|--password=)[^ ]+/\1[REDACTED]/g'
    )"

    log "ERROR: REDCap configuration table is not available."
    log "MySQL diagnostic: ${mysql_error:-no client error text returned}"
    exit 1
fi

base_url="https://${WEBSITE_HOSTNAME}/"
contact_name="$(get_setting RedcapContactName)"
contact_email="$(get_setting RedcapContactEmail)"

base_url_b64="$(as_base64 "$base_url")"
storage_account_b64="$(as_base64 "$storage_account")"
storage_key_b64="$(as_base64 "$storage_key")"
storage_container_b64="$(as_base64 "$storage_container")"
contact_name_b64="$(as_base64 "$contact_name")"
contact_email_b64="$(as_base64 "$contact_email")"

"${mysql_command[@]}" <<EOF_SQL
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('redcap_base_url', FROM_BASE64('${base_url_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_app_name', FROM_BASE64('${storage_account_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_app_secret', FROM_BASE64('${storage_key_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_container', FROM_BASE64('${storage_container_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('edoc_storage_option', '4');
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_quickstart', '1');
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('database_query_tool_enabled', '1');
EOF_SQL

if [ -n "$contact_name" ] && [ -n "$contact_email" ]; then
    "${mysql_command[@]}" <<EOF_SQL
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('project_contact_name', FROM_BASE64('${contact_name_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('project_contact_email', FROM_BASE64('${contact_email_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('homepage_contact', FROM_BASE64('${contact_name_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('homepage_contact_email', FROM_BASE64('${contact_email_b64}'));
EOF_SQL
else
    log "REDCap contact settings are incomplete; leaving existing contact values unchanged."
fi

azure_comm_api_endpoint="$(get_setting AzureCommApiEndpoint)"
azure_comm_api_key="$(get_setting AzureCommApiKey)"
azure_comm_from_email="$(get_setting AzureCommFromEmail)"

if [ -n "$azure_comm_api_endpoint" ] && [ -n "$azure_comm_api_key" ] && [ -n "$azure_comm_from_email" ]; then
    if [[ ! "$azure_comm_from_email" =~ ^[^@]+@[^@]+$ ]]; then
        log "ERROR: AzureCommFromEmail is not a valid sender address."
        exit 1
    fi

    azure_comm_api_endpoint_b64="$(as_base64 "$azure_comm_api_endpoint")"
    azure_comm_api_key_b64="$(as_base64 "$azure_comm_api_key")"
    azure_comm_from_email_b64="$(as_base64 "$azure_comm_from_email")"

    "${mysql_command[@]}" <<EOF_SQL
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_comm_api_endpoint', FROM_BASE64('${azure_comm_api_endpoint_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('azure_comm_api_key', FROM_BASE64('${azure_comm_api_key_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('from_email', FROM_BASE64('${azure_comm_from_email_b64}'));
REPLACE INTO \`${db_name}\`.redcap_config (field_name, value) VALUES ('email_logging_enable_global', '1');
EOF_SQL

    log "REDCap ACS/email configuration applied using the authoritative Azure-managed sender domain."
else
    log "REDCap ACS settings are not available yet; post-provision bootstrap will set them and restart the app."
fi
