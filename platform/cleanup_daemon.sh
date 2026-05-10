#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="/home/ec2-user/devops-sandbox"
SCRIPT_DIR="${ROOT_DIR}/platform"
LOG_FILE="${ROOT_DIR}/logs/cleanup.log"

mkdir -p "${ROOT_DIR}/logs"

log() {
  echo "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] $*" | tee -a "$LOG_FILE"
}

log "Cleanup daemon started (PID $$)"

while true; do
  NOW=$(date -u +%s)
  for STATE_FILE in "${ROOT_DIR}"/envs/*.json; do
    [[ -f "$STATE_FILE" ]] || continue
    ENV_ID=$(jq -r '.id' "$STATE_FILE" 2>/dev/null) || continue
    EXPIRES_AT=$(jq -r '.expires_at' "$STATE_FILE" 2>/dev/null) || continue

    if [[ "$NOW" -ge "$EXPIRES_AT" ]]; then
      log "TTL expired for $ENV_ID — destroying"
      bash "${SCRIPT_DIR}/destroy_env.sh" "$ENV_ID" >> "$LOG_FILE" 2>&1 \
        && log "Destroyed $ENV_ID" \
        || log "ERROR destroying $ENV_ID"
    fi
  done
  sleep 60
done
