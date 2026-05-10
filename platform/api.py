#!/usr/bin/env python3
import os, json, subprocess, glob
from flask import Flask, request, jsonify
from datetime import datetime

app = Flask(__name__)
ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLATFORM_DIR = os.path.join(ROOT_DIR, "platform")
ENVS_DIR = os.path.join(ROOT_DIR, "envs")
LOGS_DIR = os.path.join(ROOT_DIR, "logs")


def load_state(env_id):
    path = os.path.join(ENVS_DIR, f"{env_id}.json")
    if not os.path.exists(path):
        return None
    with open(path) as f:
        return json.load(f)


def all_envs():
    states = []
    for path in glob.glob(os.path.join(ENVS_DIR, "*.json")):
        try:
            with open(path) as f:
                states.append(json.load(f))
        except:
            pass
    return states


# POST /envs — create environment
@app.route("/envs", methods=["POST"])
def create_env():
    body = request.get_json() or {}
    name = body.get("name")
    ttl = body.get("ttl", 1800)
    if not name:
        return jsonify({"error": "name is required"}), 400

    result = subprocess.run(
        ["bash", os.path.join(PLATFORM_DIR, "create_env.sh"), name, str(ttl)],
        capture_output=True, text=True
    )
    if result.returncode != 0:
        return jsonify({"error": result.stderr}), 500

    # Extract env ID from output
    env_id = None
    for line in result.stdout.splitlines():
        if "ID:" in line:
            env_id = line.split("ID:")[1].strip()
            break

    state = load_state(env_id) if env_id else None
    return jsonify({"message": "created", "env": state, "output": result.stdout}), 201


# GET /envs — list all active envs with TTL remaining
@app.route("/envs", methods=["GET"])
def list_envs():
    now = int(datetime.utcnow().timestamp())
    envs = []
    for s in all_envs():
        s["ttl_remaining"] = max(0, s["expires_at"] - now)
        envs.append(s)
    return jsonify(envs)


# DELETE /envs/:id — destroy environment
@app.route("/envs/<env_id>", methods=["DELETE"])
def destroy_env(env_id):
    if not load_state(env_id):
        return jsonify({"error": "env not found"}), 404

    result = subprocess.run(
        ["bash", os.path.join(PLATFORM_DIR, "destroy_env.sh"), env_id],
        capture_output=True, text=True
    )
    if result.returncode != 0:
        return jsonify({"error": result.stderr}), 500

    return jsonify({"message": f"destroyed {env_id}"})


# GET /envs/:id/logs — last 100 lines of app.log
@app.route("/envs/<env_id>/logs", methods=["GET"])
def get_logs(env_id):
    # Check archived too
    log_path = os.path.join(LOGS_DIR, env_id, "app.log")
    if not os.path.exists(log_path):
        log_path = os.path.join(LOGS_DIR, "archived", env_id, "app.log")
    if not os.path.exists(log_path):
        return jsonify({"error": "log file not found"}), 404

    result = subprocess.run(["tail", "-n", "100", log_path], capture_output=True, text=True)
    return jsonify({"env_id": env_id, "logs": result.stdout.splitlines()})


# GET /envs/:id/health — last 10 health check results
@app.route("/envs/<env_id>/health", methods=["GET"])
def get_health(env_id):
    log_path = os.path.join(LOGS_DIR, env_id, "health.log")
    if not os.path.exists(log_path):
        return jsonify({"env_id": env_id, "results": [], "message": "no health data yet"})

    result = subprocess.run(["tail", "-n", "10", log_path], capture_output=True, text=True)
    lines = [l for l in result.stdout.splitlines() if l.strip()]
    parsed = []
    for line in lines:
        try:
            parsed.append(json.loads(line))
        except:
            parsed.append({"raw": line})
    return jsonify({"env_id": env_id, "results": parsed})


# POST /envs/:id/outage — trigger outage simulation
@app.route("/envs/<env_id>/outage", methods=["POST"])
def simulate_outage(env_id):
    if not load_state(env_id):
        return jsonify({"error": "env not found"}), 404

    body = request.get_json() or {}
    mode = body.get("mode")
    if not mode:
        return jsonify({"error": "mode is required (crash|pause|network|recover)"}), 400

    result = subprocess.run(
        ["bash", os.path.join(PLATFORM_DIR, "simulate_outage.sh"),
         "--env", env_id, "--mode", mode],
        capture_output=True, text=True
    )
    if result.returncode != 0:
        return jsonify({"error": result.stderr}), 500

    return jsonify({"message": f"outage simulated", "mode": mode, "output": result.stdout})


if __name__ == "__main__":
    os.makedirs(ENVS_DIR, exist_ok=True)
    os.makedirs(LOGS_DIR, exist_ok=True)
    app.run(host="0.0.0.0", port=8080, debug=False)
