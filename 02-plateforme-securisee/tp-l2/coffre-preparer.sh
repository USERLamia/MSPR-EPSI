#!/usr/bin/env bash
# À lancer UNE SEULE FOIS, juste après l'initialisation d'OpenBao.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
ROOT=$(awk '/Initial Root Token:/ {print $4}' "$CLES/init.txt")
bao() { docker compose exec -T -e BAO_TOKEN="$ROOT" openbao bao "$@"; }
bao secrets enable -path=culinova kv-v2                               # le rangement des secrets
bao policy write deploiement - < "$(dirname "$0")/openbao/politique-deploiement.hcl"
bao policy write grafana     - < "$(dirname "$0")/openbao/politique-grafana.hcl"
bao token create -policy=deploiement -period=768h -field=token > "$CLES/token-deploiement"
chmod 600 "$CLES/token-deploiement"
echo "Coffre prêt : rangement 'culinova', 2 règles d'accès, jeton de démarrage créé."
