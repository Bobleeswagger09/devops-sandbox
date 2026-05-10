#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

docker rm -f sandbox-nginx 2>/dev/null || true

docker run -d \
  --name sandbox-nginx \
  --restart unless-stopped \
  --add-host host.docker.internal:host-gateway \
  -p 80:80 \
  -v "${ROOT_DIR}/nginx/nginx.conf:/etc/nginx/nginx.conf:ro" \
  -v "${ROOT_DIR}/nginx/conf.d:/etc/nginx/conf.d:ro" \
  nginx:alpine

echo "[nginx] Started on port 80"
