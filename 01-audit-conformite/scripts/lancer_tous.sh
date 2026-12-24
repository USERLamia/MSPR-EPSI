#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust – Carte 1.4
# Lance tous les scripts de vérification, l'un après l'autre, puis affiche
# un résumé : une ligne de conclusion par constat.
#
# Usage : ./lancer_tous.sh [dossier_du_labo]
# Chaque script écrit sa preuve dans ~/Bureau/mspr/preuves/audit/<ID>/
# =============================================================================
set -u
ICI="$(cd "$(dirname "$0")" && pwd)"
LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
RESUME=""
for s in "$ICI"/C-04_*.sh "$ICI"/L-*.sh; do
  [ -e "$s" ] || continue
  ID="$(basename "$s" | cut -d_ -f1)"
  echo "##### $ID #####"
  # On garde la ligne qui commence par « => » : c'est la conclusion du script.
  CONCLU="$(bash "$s" "$LABO" | tee /dev/stderr | grep -m1 -E '^=> [CL]-[0-9]+')"
  RESUME="$RESUME\n$CONCLU"
  echo
done
echo "================ RÉSUMÉ ================"
echo -e "$RESUME"
