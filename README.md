# DevOps Sandbox Platform

A self-service platform for spinning up isolated temporary environments, deploying apps, simulating outages, and monitoring health — all on a single Linux VM.

---

## Architecture┌─────────────────────────────────────┐
                    │           User / Client              │
                    └──────────────┬──────────────────────┘
                                   │ HTTP
                    ┌──────────────▼──────────────────────┐
                    │         Control Plane                │
                    │  ┌─────────────┐  ┌──────────────┐  │
                    │  │  Makefile   │  │  Flask API   │  │
                    │  │  (CLI UX)   │  │  :8080       │  │
                    │  └──────┬──────┘  └──────┬───────┘  │
                    │         └────────┬─────────┘         │
                    │    ┌─────────────▼──────────────┐    │
                    │    │       Shell Scripts         │    │
                    │    │  create_env.sh              │    │
                    │    │  destroy_env.sh             │    │
                    │    │  simulate_outage.sh         │    │
                    │    └─────────────┬──────────────┘    │
                    └──────────────────│───────────────────┘
                                       │
                    ┌──────────────────▼───────────────────┐
                    │         Runtime (Docker)              │
                    │  ┌──────────┐  ┌────────────────┐    │
                    │  │  Nginx   │  │  Env Container │    │
                    │  │  :80     ├─►│  :PORT/health  │    │
                    │  │  conf.d/ │  │  (per env net) │    │
                    │  └──────────┘  └────────────────┘    │
                    └───────────────────────────────────────┘
                                       │
                    ┌──────────────────▼───────────────────┐
                    │        Supporting Services            │
                    │  ┌─────────────┐  ┌──────────────┐   │
                    │  │   Health    │  │   Cleanup    │   │
                    │  │   Monitor  │  │   Daemon     │   │
                    │  │   (30s)    │  │   (60s TTL)  │   │
                    │  └─────────────┘  └──────────────┘   │
                    │  ┌─────────────┐  ┌──────────────┐   │
                    │  │  Log        │  │  State Files │   │
                    │  │  Shipper   │  │  envs/*.json │   │
                    │  └─────────────┘  └──────────────┘   │
                    └───────────────────────────────────────┘---

## Prerequisites

- Linux VM (Amazon Linux 2 / Ubuntu / Debian)
- Docker
- Python 3 + pip
- `jq`
- `make`
- Port 80 open in your cloud security group

### Install on Amazon Linux 2

```bash
sudo amazon-linux-extras install docker -y
sudo systemctl enable --now docker
sudo usermod -aG docker $USER
newgrp docker
sudo curl -Lo /usr/local/bin/jq https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-amd64
sudo chmod +x /usr/local/bin/jq
pip3 install flask
```

---

## Quick Start

From zero to first running environment in 5 commands:

```bash
git clone https://github.com/<your-username>/devops-sandbox.git
cd devops-sandbox
make up
make create        # enter name: myapp, TTL: 300
make health
```

---

## Demo Walkthrough

### 1. Start the platform
```bash
make up
```

### 2. Create an environment
```bash
make create
# name: myapp
# TTL: 600
```

### 3. Check health
```bash
make health
```

### 4. Hit the environment directly
```bash
curl http://localhost/env-myapp-<id>/
curl http://localhost/env-myapp-<id>/health
```

### 5. Simulate an outage
```bash
make simulate ENV=env-myapp-<id> MODE=crash
```

### 6. Watch the monitor detect degradation
```bash
tail -f logs/monitor.log
# wait ~90s to see DEGRADED warning
```

### 7. Recover
```bash
make simulate ENV=env-myapp-<id> MODE=recover
```

### 8. Destroy manually
```bash
make destroy ENV=env-myapp-<id>
```

### 9. Auto-destroy
Environments are automatically destroyed when their TTL expires.
The cleanup daemon checks every 60 seconds and calls `destroy_env.sh`.

```bash
tail -f logs/cleanup.log
```

---

## API Reference

Base URL: `http://<vm-ip>:8080`

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/envs` | Create environment `{"name":"x","ttl":300}` |
| GET | `/envs` | List all active envs + TTL remaining |
| DELETE | `/envs/:id` | Destroy environment |
| GET | `/envs/:id/logs` | Last 100 lines of app.log |
| GET | `/envs/:id/health` | Last 10 health check results |
| POST | `/envs/:id/outage` | Trigger simulation `{"mode":"crash"}` |

---

## Makefile Targets

| Target | Description |
|--------|-------------|
| `make up` | Start Nginx, API, monitor, cleanup daemon |
| `make down` | Stop everything and destroy all envs |
| `make create` | Create a new environment (interactive) |
| `make destroy ENV=<id>` | Destroy a specific environment |
| `make logs ENV=<id>` | Tail app logs for an environment |
| `make health` | Show all env health statuses |
| `make simulate ENV=<id> MODE=<mode>` | Run outage simulation |
| `make clean` | Wipe all state, logs, and archives |

---

## Log Shipping

Uses **Approach A** — simple Docker log tailing:

```bash
docker logs -f $CONTAINER_ID >> logs/$ENV_ID/app.log &
```

The PID is stored in the state file and killed on destroy to prevent zombie processes.

---

## Nginx Networking

Nginx runs as a Docker container with `--add-host host.docker.internal:host-gateway`.
Each environment gets a config written to `nginx/conf.d/$ENV_ID.conf` on create
and deleted on destroy. Nginx is reloaded after every change via `nginx -s reload`.

App containers bind to random host ports (4000–9000). Nginx proxies to them via
`host.docker.internal:<port>` so no custom Docker networking is needed between
the Nginx container and app containers.

---

## Known Limitations

- The demo app is a minimal Python HTTP server — replace with any real app image
- Log shipping uses Approach A (simple) — no Loki/Fluentd aggregation
- API runs as Flask dev server — use gunicorn for production
- `host.docker.internal` requires Docker 20.10+ on Linux
- State files are local — no distributed state, single VM only
- Prometheus/Grafana integration not included (optional extra credit)
- Port range 4000–9000 allows max ~5000 concurrent environments
