#!/usr/bin/env bash
# Contrôle bloquant (T-04) : chaque product_master_id doit être unique.
# Règle : standard qualité v1.3 (unicité 100 %, blocage de la publication). Constat C-37, action A-33.
# Usage : controle_unicite.sh [table]   (par défaut : source.product_master)
# Code de retour : 0 = feu vert, 3 = publication bloquée.
# Exemple : bash tp-l2/controle_unicite.sh && echo PUBLICATION LANCEE
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/config.sh"
cd "$LAB"
TABLE="${1:-source.product_master}"
case "$TABLE" in *[!a-z0-9_.]*) echo "Nom de table refusé : $TABLE" >&2; exit 2;; esac

NB_DOUBLONS=$(docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tA' <<SQL
SELECT count(*) FROM (SELECT product_master_id FROM $TABLE GROUP BY product_master_id HAVING count(*) > 1) d;
SQL
)
echo "Contrôle unicité product_master_id sur $TABLE - $(date '+%F %T %Z')"
if [ "$NB_DOUBLONS" -gt 0 ]; then
  echo "PUBLICATION BLOQUÉE : $NB_DOUBLONS product_master_id en double"
  exit 3
fi
echo "CONTRÔLE OK : aucun doublon, publication autorisée"
exit 0
