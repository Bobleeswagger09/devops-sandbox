#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

NAME="${1:-}"
TTL="${2:-1800}"

if [[ -z "$NAME" ]]; then
  echo "Usage: $0 <name> [ttl_seconds]"
  exit 1
fi

ENV_ID="env-$(echo "$NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/-*$//')-$(date +%s)"
NETWORK="${ENV_ID}-net"
CONTAINER="${ENV_ID}-app"
PORT=$(shuf -i 4000-9000 -n 1)
CREATED_AT=$(date -u +%s)
STATE_FILE="${ROOT_DIR}/envs/${ENV_ID}.json"
LOG_DIR="${ROOT_DIR}/logs/${ENV_ID}"

echo "[create] Starting environment: $ENV_ID"

mkdir -p "$LOG_DIR"

docker network create "$NETWORK"

docker run -d \
  --name "$CONTAINER" \
  --network "$NETWORK" \
  --label "sandbox.env=${ENV_ID}" \
  -p "${PORT}:8080" \
  python:3.11-alpine \
  sh -c 'mkdir -p /app && echo "from http.server import HTTPServer, BaseHTTPRequestHandler
import json
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == \"/health\":
            self.send_response(200)
            self.send_header(\"Content-Type\",\"application/json\")
            self.end_headers()
            self.wfile.write(json.dumps({\"status\":\"ok\",\"env\":\"'$ENV_ID'\"}).encode())
        else:
            self.send_response(200)
            self.send_header(\"Content-Type\",\"text/plain\")
            self.end_headers()
            self.wfile.write(b\"Hello from '${ENV_ID}'\")
    def log_message(self,*a): pass
HTTPServer((\"\",8080),H).serve_forever()
" > /app/app.py && python /app/app.py'

# Log shipping
docker logs -f "$CONTAINER" >> "${LOG_DIR}/app.log" 2>&1 &
LOG_PID=$!

# Write nginx config — full server block per env
NGINX_CONF="${ROOT_DIR}/nginx/conf.d/${ENV_ID}.conf"
cat > "$NGINX_CONF" <<EOF
server {
    listen 80;

    location /${ENV_ID}/ {
        proxy_pass http://host.docker.internal:${PORT}/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Env-ID ${ENV_ID};
    }
}
EOF

# Reload nginx
docker exec sandbox-nginx nginx -s reload 2>/dev/null || true

# Write state file atomically
EXPIRES_AT=$(( CREATED_AT + TTL ))
TEMP_FILE="${STATE_FILE}.tmp"
cat > "$TEMP_FILE" <<EOF
{
  "id": "${ENV_ID}",
  "name": "${NAME}",
  "container": "${CONTAINER}",
  "network": "${NETWORK}",
  "port": ${PORT},
  "created_at": ${CREATED_AT},
  "expires_at": ${EXPIRES_AT},
  "ttl": ${TTL},
  "log_pid": ${LOG_PID},
  "status": "running"
}
EOF
mv "$TEMP_FILE" "$STATE_FILE"

echo ""
echo "✓ Environment ready"
echo "  ID:      $ENV_ID"
echo "  URL:     http://<your-vm-ip>/${ENV_ID}/"
echo "  Port:    $PORT"
echo "  TTL:     ${TTL}s (expires at $(date -u -d @${EXPIRES_AT} '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -r ${EXPIRES_AT} '+%Y-%m-%dT%H:%M:%SZ'))"
