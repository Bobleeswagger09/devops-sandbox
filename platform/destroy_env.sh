#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

ENV_ID="${1:-}"
if [[ -z "$ENV_ID" ]]; then
  echo "Usage: $0 <env-id>"
  exit 1
fi

STATE_FILE="${ROOT_DIR}/envs/${ENV_ID}.json"
if [[ ! -f "$STATE_FILE" ]]; then
  echo "[destroy] State file not found: $STATE_FILE"
  exit 1
fi

echo "[destroy] Tearing down: $ENV_ID"

# Parse state
CONTAINER=$(jq -r '.container' "$STATE_FILE")
NETWORK=$(jq -r '.network' "$STATE_FILE")
LOG_PID=$(jq -r '.log_pid' "$STATE_FILE")

# Kill log shipper
if kill -0 "$LOG_PID" 2>/dev/null; then
  kill "$LOG_PID" && echo "[destroy] Killed log shipper PID $LOG_PID"
fi

# Stop and remove all containers with this env label
docker ps -q --filter "label=sandbox.env=${ENV_ID}" | xargs -r docker stop
docker ps -aq --filter "label=sandbox.env=${ENV_ID}" | xargs -r docker rm

# Remove Docker network
docker network rm "$NETWORK" 2>/dev/null || true

# Remove nginx config and reload
NGINX_CONF="${ROOT_DIR}/nginx/conf.d/${ENV_ID}.conf"
rm -f "$NGINX_CONF"
docker exec sandbox-nginx nginx -s reload 2>/dev/null || true

# Archive logs
ARCHIVE_DIR="${ROOT_DIR}/logs/archived/${ENV_ID}"
LOG_DIR="${ROOT_DIR}/logs/${ENV_ID}"
if [[ -d "$LOG_DIR" ]]; then
  mkdir -p "$ARCHIVE_DIR"
  mv "$LOG_DIR"/* "$ARCHIVE_DIR"/ 2>/dev/null || true
  rmdir "$LOG_DIR" 2>/dev/null || true
fi

# Delete state file
rm -f "$STATE_FILE"

echo "[destroy] Done: $ENV_ID"
