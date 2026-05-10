ROOT_DIR := $(shell pwd)
PLATFORM := $(ROOT_DIR)/platform

.PHONY: up down create destroy logs health simulate clean

up:
	bash $(PLATFORM)/start_nginx.sh
	nohup bash $(ROOT_DIR)/monitor/health_monitor.sh > $(ROOT_DIR)/logs/monitor.log 2>&1 & echo "Monitor PID: $$!"
	nohup python3 $(PLATFORM)/api.py > $(ROOT_DIR)/logs/api.log 2>&1 & echo "API PID: $$!"
	nohup bash $(PLATFORM)/cleanup_daemon.sh > $(ROOT_DIR)/logs/cleanup.log 2>&1 & echo "Daemon PID: $$!"
	@echo "✓ Platform is up"

down:
	@echo "Stopping all services..."
	-pkill -f "health_monitor.sh"
	-pkill -f "api.py"
	-pkill -f "cleanup_daemon.sh"
	@for f in $(ROOT_DIR)/envs/*.json; do \
		[ -f "$$f" ] || continue; \
		ENV_ID=$$(jq -r '.id' $$f); \
		bash $(PLATFORM)/destroy_env.sh $$ENV_ID; \
	done
	-docker rm -f sandbox-nginx
	@echo "✓ Platform is down"

create:
	@read -p "Environment name: " NAME; \
	read -p "TTL in seconds [1800]: " TTL; \
	TTL=$${TTL:-1800}; \
	bash $(PLATFORM)/create_env.sh $$NAME $$TTL

destroy:
	@[ -n "$(ENV)" ] || (echo "Usage: make destroy ENV=<env-id>" && exit 1)
	bash $(PLATFORM)/destroy_env.sh $(ENV)

logs:
	@[ -n "$(ENV)" ] || (echo "Usage: make logs ENV=<env-id>" && exit 1)
	tail -f $(ROOT_DIR)/logs/$(ENV)/app.log

health:
	@echo "=== Environment Health Status ==="
	@for f in $(ROOT_DIR)/envs/*.json; do \
		[ -f "$$f" ] || continue; \
		ENV_ID=$$(jq -r '.id' $$f | tr -d '[:space:]'); \
		STATUS=$$(jq -r '.status' $$f | tr -d '[:space:]'); \
		EXPIRES=$$(jq -r '.expires_at' $$f | tr -d '[:space:]'); \
		NOW=$$(date +%s); \
		TTL_LEFT=$$((EXPIRES - NOW)); \
		echo "  $$ENV_ID | status=$$STATUS | ttl_remaining=$${TTL_LEFT}s"; \
		tail -1 $(ROOT_DIR)/logs/$$ENV_ID/health.log 2>/dev/null | jq -r '"last_check: \(.timestamp) status=\(.status) latency=\(.latency_ms)ms"' 2>/dev/null || true; \
	done

simulate:
	@[ -n "$(ENV)" ] || (echo "Usage: make simulate ENV=<env-id> MODE=<mode>" && exit 1)
	@[ -n "$(MODE)" ] || (echo "Usage: make simulate ENV=<env-id> MODE=<mode>" && exit 1)
	bash $(PLATFORM)/simulate_outage.sh --env $(ENV) --mode $(MODE)

clean:
	@echo "Wiping all state, logs and archives..."
	rm -rf $(ROOT_DIR)/envs/*.json
	rm -rf $(ROOT_DIR)/logs/*
	rm -rf $(ROOT_DIR)/nginx/conf.d/*.conf
	@echo "✓ Clean"
