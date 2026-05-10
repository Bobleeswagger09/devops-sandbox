#!/usr/bin/env bash

ROOT_DIR="/home/ec2-user/devops-sandbox"
ENVS_DIR="${ROOT_DIR}/envs"
LOGS_DIR="${ROOT_DIR}/logs"

log_health() {
    local env_id=$1
    local status=$2
    local latency=$3
    local log_file="${LOGS_DIR}/${env_id}/health.log"
    mkdir -p "$(dirname "$log_file")"
    echo "{\"timestamp\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\",\"status\":${status},\"latency_ms\":${latency}}" >> "$log_file"
}

update_status() {
    local env_id=$1
    local new_status=$2
    local state_file="${ENVS_DIR}/${env_id}.json"
    local tmp="${state_file}.tmp"
    jq --arg s "$new_status" '.status = $s' "$state_file" > "$tmp" && mv "$tmp" "$state_file"
}

echo "[monitor] Health monitor started (PID $$)"

declare -A FAIL_COUNTS

while true; do
    for STATE_FILE in "${ENVS_DIR}"/*.json; do
        [[ -f "$STATE_FILE" ]] || continue

        ENV_ID=$(jq -r '.id' "$STATE_FILE" 2>/dev/null) || continue
        PORT=$(jq -r '.port' "$STATE_FILE" 2>/dev/null) || continue

        echo "[monitor] Checking $ENV_ID on port $PORT"

        START=$(date +%s%3N)
        HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
            --max-time 5 "http://localhost:${PORT}/health" 2>/dev/null)
        END=$(date +%s%3N)
        LATENCY=$(( END - START ))

        echo "[monitor] $ENV_ID → status=$HTTP_STATUS latency=${LATENCY}ms"

        log_health "$ENV_ID" "$HTTP_STATUS" "$LATENCY"

        if [[ "$HTTP_STATUS" == "200" ]]; then
            FAIL_COUNTS[$ENV_ID]=0
            CURRENT=$(jq -r '.status' "$STATE_FILE")
            if [[ "$CURRENT" == "degraded" ]]; then
                update_status "$ENV_ID" "running"
                echo "[monitor] $(date -u +%Y-%m-%dT%H:%M:%SZ) $ENV_ID recovered"
            fi
        else
            FAIL_COUNTS[$ENV_ID]=$(( ${FAIL_COUNTS[$ENV_ID]:-0} + 1 ))
            echo "[monitor] $(date -u +%Y-%m-%dT%H:%M:%SZ) $ENV_ID unhealthy (status=$HTTP_STATUS, fails=${FAIL_COUNTS[$ENV_ID]})"

            if [[ ${FAIL_COUNTS[$ENV_ID]} -ge 3 ]]; then
                echo "[monitor] WARNING: $ENV_ID is DEGRADED after 3 consecutive failures"
                update_status "$ENV_ID" "degraded"
            fi
        fi
    done

    sleep 30
done
