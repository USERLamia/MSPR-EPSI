#!/usr/bin/env bash
# Test T-14 : on restaure une sauvegarde dans une base vide, à part (conteneur restore-test),
# puis on compare le nombre de lignes de chaque table avec la base du labo.
# Version combinée (équipe) : base du dépôt + choix du fichier et code de retour (version d'Olive)
# + schéma de test tp_test exclu de la comparaison.
# Usage : test_restauration.sh [fichier.sql.gz]   (par défaut : la dernière sauvegarde de $DEST)
# Code de retour : 0 = conforme, 4 = différences, 5 = erreurs pendant la restauration.
set -euo pipefail
ICI="$(cd "$(dirname "$0")" && pwd)"          # dossier des scripts, en chemin complet
source "$ICI/config.sh"
FICHIER="${1:-$(ls -t "$DEST"/pg_dumpall_*.sql.gz | head -1)}"
FICHIER="$(cd "$(dirname "$FICHIER")" && pwd)/$(basename "$FICHIER")"   # avant le cd
cd "$LAB"
trap 'docker rm -f restore-test > /dev/null 2>&1 || true' EXIT   # nettoyage même en cas d'échec

echo "Test de restauration - $(date '+%F %T %Z')"
echo "== Sauvegarde testée : $FICHIER"
echo "== 1. Le fichier est-il intact ?"
(cd "$(dirname "$FICHIER")" && sha256sum -c "$(basename "$FICHIER").sha256")
DB=$(docker compose exec -T postgres sh -c 'printf %s "$POSTGRES_DB"')
docker rm -f restore-test > /dev/null 2>&1 || true
echo "== 2. Restauration dans une base vide (conteneur restore-test)"
DEBUT=$(date +%s)
docker run -d --name restore-test -e POSTGRES_PASSWORD=test-temporaire postgres:16-alpine > /dev/null
until docker logs restore-test 2>&1 | grep -q "PostgreSQL init process complete"; do sleep 1; done
until docker exec restore-test pg_isready -U postgres > /dev/null 2>&1; do sleep 1; done
gunzip -c "$FICHIER" | docker exec -i restore-test psql -q -U postgres -d postgres > /tmp/restauration.log 2>&1 || true
FIN=$(date +%s)
NB_ERREURS=$(grep -c ERROR /tmp/restauration.log || true)
echo "   Durée de la restauration : $((FIN - DEBUT)) secondes (objectif RTO : 4 h)"
echo "   Erreurs pendant la restauration : $NB_ERREURS (voir /tmp/restauration.log)"
echo "== 3. Bases présentes après restauration"
docker exec restore-test psql -U postgres -At -c "SELECT datname FROM pg_database WHERE NOT datistemplate ORDER BY 1"
echo "== 4. Comparaison du nombre de lignes, table par table (base $DB, sans le schéma de test tp_test)"
docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At -F";"' < "$ICI/compter_lignes.sql" \
  | grep -v '^tp_test\.' > /tmp/lignes_labo.txt || true
docker exec -i restore-test psql -U postgres -d "$DB" -At -F";" < "$ICI/compter_lignes.sql" \
  | grep -v '^tp_test\.' > /tmp/lignes_restaurees.txt || true
NB_TABLES=$(wc -l < /tmp/lignes_labo.txt)
echo "   Tables comptées : $NB_TABLES"
CODE=0
if [ "$NB_TABLES" -eq 0 ]; then
  echo "   RÉSULTAT : aucune table comptée, le test n'a pas pu comparer."
  CODE=4
elif diff /tmp/lignes_labo.txt /tmp/lignes_restaurees.txt; then
  echo "   RÉSULTAT : 0 différence. La restauration est complète."
else
  echo "   RÉSULTAT : il y a des différences (lignes ci-dessus)."
  CODE=4
fi
if [ "$NB_ERREURS" -gt 0 ] && [ "$CODE" -eq 0 ]; then
  echo "   ATTENTION : $NB_ERREURS erreur(s) pendant la restauration."
  CODE=5
fi
echo "== 5. Nettoyage du conteneur de test (code de retour : $CODE)"
exit $CODE
