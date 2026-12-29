#!/usr/bin/env bash
# L5 : lance les trois étapes du pilotage et range les preuves dans preuves/L5/resultats.
#   1. Indicateurs du labo (vues SQL pilotage.v_kpi_labo et v_previa_segments)  -> test T-07
#   2. Action de sobriété : historique LegacyBuy en Parquet, mesurée avant/après -> test T-06
#   3. Tableau de bord HTML régénéré à partir des étapes 1 et 2
#
# A lancer depuis le dossier du labo, socle démarré (bash scripts/start-core.sh)
# et toolbox construite (docker compose --profile tools build toolbox) :
#   bash preuves/L5/lancer_l5.sh

set -euo pipefail

DOSSIER=preuves/L5
RES="$DOSSIER/resultats"
mkdir -p "$RES" "$DOSSIER/travail"
JOURNAL="$RES/journal_$(date +%Y-%m-%d).txt"
: > "$JOURNAL"

toolbox() {
  docker compose --profile tools run --rm -T --no-deps \
    --user "$(id -u):$(id -g)" -e HOME=/tmp toolbox python "$@"
}

echo "== L5 du $(date '+%d/%m/%Y %H:%M:%S') ==" | tee -a "$JOURNAL"

echo "" | tee -a "$JOURNAL"
echo "-- Étape 1 : indicateurs calculés sur le labo (T-07)" | tee -a "$JOURNAL"
docker compose exec -T postgres psql -U culinova -d culinova < "$DOSSIER/l5_kpi.sql" 2>&1 | tee -a "$JOURNAL"

echo "" | tee -a "$JOURNAL"
echo "-- Étape 2 : action de sobriété (T-06)" | tee -a "$JOURNAL"
toolbox "$DOSSIER/l5_sobriete.py" 2>&1 | tee -a "$JOURNAL"

echo "" | tee -a "$JOURNAL"
echo "-- Étape 3 : tableau de bord" | tee -a "$JOURNAL"
toolbox "$DOSSIER/l5_tableau_de_bord.py" 2>&1 | tee -a "$JOURNAL"

echo "" | tee -a "$JOURNAL"
echo "Terminé. Preuves dans $RES :" | tee -a "$JOURNAL"
ls -l "$RES" | tee -a "$JOURNAL"
