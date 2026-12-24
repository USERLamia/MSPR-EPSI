#!/usr/bin/env bash
# Crée de nouveaux mots de passe au hasard, les applique dans PostgreSQL
# et les range dans OpenBao. On relance ce script pour la ROTATION.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
ROOT=$(awk '/Initial Root Token:/ {print $4}' "$CLES/init.txt")
bao() { docker compose exec -T -e BAO_TOKEN="$ROOT" openbao bao "$@"; }
mdp() { openssl rand -hex 20; }
PGU=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_USER"')
DB=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_DB"')
NOUVEAU_PG=$(mdp)
NOUVEAU_GRAFANA=$(mdp)
# 1. On change les mots de passe dans PostgreSQL
docker compose exec -T postgres psql -q -v ON_ERROR_STOP=1 -U "$PGU" -d "$DB" <<SQL
ALTER USER "$PGU" PASSWORD '$NOUVEAU_PG';
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana_lecture') THEN
    CREATE ROLE grafana_lecture LOGIN;
  END IF;
END \$\$;
ALTER ROLE grafana_lecture PASSWORD '$NOUVEAU_GRAFANA';
SQL
# 2. On les range dans le coffre
bao kv put culinova/postgres user="$PGU" password="$NOUVEAU_PG" > /dev/null
bao kv put culinova/grafana-lecture user=grafana_lecture password="$NOUVEAU_GRAFANA" > /dev/null
echo "$(date '+%F %T') : mots de passe changés dans PostgreSQL et rangés dans OpenBao."
echo "Relance maintenant le labo avec : bash tp-l2/demarrer.sh"
