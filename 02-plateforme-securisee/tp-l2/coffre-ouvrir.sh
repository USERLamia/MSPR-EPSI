#!/usr/bin/env bash
# Déverrouille OpenBao. Il est verrouillé à chaque démarrage : c'est normal.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
CLE=$(awk '/Unseal Key 1:/ {print $4}' "$CLES/init.txt")
docker compose exec -T openbao bao operator unseal "$CLE" > /dev/null
docker compose exec -T openbao bao status | grep -E "Initialized|Sealed"
