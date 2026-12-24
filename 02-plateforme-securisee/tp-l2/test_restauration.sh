#!/usr/bin/env bash
# Test T-14 : on restaure la dernière sauvegarde dans une base vide, à part,
# puis on compare le nombre de lignes de chaque table avec la base du labo.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$LAB"
DERNIER=$(ls -t "$DEST"/pg_dumpall_*.sql.gz | head -1)
echo "== Sauvegarde testée : $DERNIER"
echo "== 1. Le fichier est-il intact ?"
(cd "$DEST" && sha256sum -c "$(basename "$DERNIER").sha256")
DB=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_DB"')
docker rm -f restore-test > /dev/null 2>&1 || true
echo "== 2. Restauration dans une base vide (conteneur restore-test)"
DEBUT=$(date +%s)
docker run -d --name restore-test -e POSTGRES_PASSWORD=test-temporaire postgres:16-alpine > /dev/null
until docker logs restore-test 2>&1 | grep -q "PostgreSQL init process complete"; do sleep 1; done
until docker exec restore-test pg_isready -U postgres > /dev/null 2>&1; do sleep 1; done
gunzip -c "$DERNIER" | docker exec -i restore-test psql -q -U postgres -d postgres > /tmp/restauration.log 2>&1 || true
FIN=$(date +%s)
echo "   Durée de la restauration : $((FIN - DEBUT)) secondes (objectif RTO : 4 h)"
echo "   Erreurs pendant la restauration : $(grep -c ERROR /tmp/restauration.log || true) (voir /tmp/restauration.log)"
echo "== 3. Bases présentes après restauration"
docker exec restore-test psql -U postgres -At -c "SELECT datname FROM pg_database WHERE NOT datistemplate ORDER BY 1"
echo "== 4. Comparaison du nombre de lignes, table par table (base $DB)"
docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At -F";"' < "$(dirname "$0")/compter_lignes.sql" > /tmp/lignes_labo.txt
docker exec -i restore-test psql -U postgres -d "$DB" -At -F";" < "$(dirname "$0")/compter_lignes.sql" > /tmp/lignes_restaurees.txt
echo "   Tables comptées : $(wc -l < /tmp/lignes_labo.txt)"
if diff /tmp/lignes_labo.txt /tmp/lignes_restaurees.txt; then
  echo "   RÉSULTAT : 0 différence. La restauration est complète."
else
  echo "   RÉSULTAT : il y a des différences (lignes ci-dessus)."
fi
docker rm -f restore-test > /dev/null
