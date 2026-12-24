#!/usr/bin/env bash
# LA commande de démarrage du labo (C-41) : coffre, secrets, puis services.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
docker compose up -d openbao
sleep 3
bash "$(dirname "$0")/coffre-ouvrir.sh"
TOKEN=$(cat "$CLES/token-deploiement")
docker compose exec -T -e BAO_TOKEN="$TOKEN" openbao bao token renew > /dev/null
lire() { docker compose exec -T -e BAO_TOKEN="$TOKEN" openbao bao kv get -field="$2" "culinova/$1"; }
export POSTGRES_PASSWORD="$(lire postgres password)"          # À ADAPTER : nom de la variable dans .env.example
export GRAFANA_PG_PASSWORD="$(lire grafana-lecture password)"
# À ADAPTER : si .env.example contient d'autres variables avec le même mot de passe
# PostgreSQL (par exemple pour l'API), ajoute-les ici :
# export AUTRE_VARIABLE="$POSTGRES_PASSWORD"
docker compose up -d
docker compose ps
