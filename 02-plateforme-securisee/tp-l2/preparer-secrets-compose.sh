#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
docker compose --profile "*" config --format json | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
noms = sorted(n for n, s in cfg["services"].items() if "POSTGRES_PASSWORD" in (s.get("environment") or {}))
out = {"services": {n: {"environment": {"POSTGRES_PASSWORD": "${POSTGRES_PASSWORD}"}} for n in noms}}
json.dump(out, open("compose.secrets.yaml", "w"), indent=2)
print("Services qui reçoivent le mot de passe PostgreSQL :", ", ".join(noms))
'
grep -q '^COMPOSE_FILE=' .env || echo 'COMPOSE_FILE=compose.yaml:compose.override.yaml:compose.secrets.yaml' >> .env
grep '^COMPOSE_FILE=' .env
