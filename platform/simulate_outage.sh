#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

ENV_ID=""
MODE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) ENV_ID="$2"; shift 2 ;;
    --mode) MODE="$2"; shift 2 ;;
    *) echo "Unknown arg: $1"; exit 1 ;;
  esac
done

if [[ -z "$ENV_ID" || -z "$MODE" ]]; then
  echo "Usage: $0 --env <env-id> --mode <crash|pause|network|recover>"
  exit 1
fi

# Safety guard — never target platform containers
PROTECTED="sandbox-nginx sandbox-daemon sandbox-api"
for P in $PROTECTED; do
  if [[ "$ENV_ID" == "$P" ]]; then
    echo "ERROR: simulation blocked — cannot target platform container '$P'"
    exit 1
  fi
done

STATE_FILE="${ROOT_DIR}/envs/${ENV_ID}.json"
if [[ ! -f "$STATE_FILE" ]]; then
  echo "ERROR: no state file for $ENV_ID"
  exit 1
fi

CONTAINER=$(jq -r '.container' "$STATE_FILE")
NETWORK=$(jq -r '.network' "$STATE_FILE")

echo "[simulate] mode=$MODE env=$ENV_ID container=$CONTAINER"

case "$MODE" in
  crash)
    docker kill "$CONTAINER"
    echo "[simulate] Container killed. Health monitor should detect within 90s."
    ;;
  pause)
    docker pause "$CONTAINER"
    echo "[simulate] Container paused. Run with --mode recover to unpause."
    ;;
  network)
    docker network disconnect "$NETWORK" "$CONTAINER"
    echo "[simulate] Network disconnected. Run with --mode recover to reconnect."
    ;;
  recover)
    # Try unpause
    docker unpause "$CONTAINER" 2>/dev/null && echo "[recover] Unpaused $CONTAINER" || true
    # Try reconnect network
    docker network connect "$NETWORK" "$CONTAINER" 2>/dev/null && echo "[recover] Reconnected to $NETWORK" || true
    # Update status back to running
    TMP="${STATE_FILE}.tmp"
    jq '.status = "running"' "$STATE_FILE" > "$TMP" && mv "$TMP" "$STATE_FILE"
    echo "[recover] Done"
    ;;
  stress)
    docker exec "$CONTAINER" sh -c "apk add --no-cache stress-ng 2>/dev/null; stress-ng --cpu 2 --timeout 60s &"
    echo "[simulate] Stress started for 60s"
    ;;
  *)
    echo "Unknown mode: $MODE"
    exit 1
    ;;
esac
