#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-10
#
# Constat à vérifier :
#   « Cartographie du SI consolidée il y a environ 6 mois, pas garantie à
#     jour. »
#   Source documentaire : annexe A2 §6
#   Référence : Bonne pratique de documentation ; ISO/IEC 27002:2022 5.9 (inventaire)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Liste les services réellement définis dans docker compose.
#   2. Cherche chaque service dans la documentation du labo (fichiers .md).
#   3. Compare la date de la documentation à celle du compose.
#   4. Donne une conclusion : la documentation décrit-elle tout ce qui tourne ?
#
# Usage :
#   ./L-10_cartographie_a_jour.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-10
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-10}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-10_verification_${HORODATAGE}.txt"
mkdir -p "$PREUVES"

# Tout ce qui suit est envoyé à la fois à l'écran et dans le fichier de preuve.
exec > >(tee "$SORTIE") 2>&1

# masque : cache la valeur de tout ce qui ressemble à un mot de passe,
# un secret ou un jeton avant de l'afficher (la preuve ne doit contenir
# aucun secret, cf. A12 §5).
masque() {
  sed -E "s/((password|passwd|pwd|secret|token|api_key|access_key)[A-Za-z_]*[\"' ]*[:=][ ]*[\"']?)[^\"' ,)]+/\1****/Ig" \
  | sed -E 's#(://[^:/@ ]+:)[^@ ]+@#\1****@#g'   # mot de passe dans une URL (user:motdepasse@)
}

# Fichiers Python des flux Prefect (ceux qui contiennent @flow ou @task).
FLUX=$(grep -rl --include='*.py' -E '@flow|@task' "$LABO" 2>/dev/null | grep -v -E '/(\.venv|venv|site-packages)/')
# Fichier docker compose du labo.
COMPOSE=$(find "$LABO" -maxdepth 2 \( -name 'docker-compose*.y*ml' -o -name 'compose*.y*ml' \) 2>/dev/null | head -1)
# Projet dbt (dossier qui contient dbt_project.yml).
DBT=$(dirname "$(find "$LABO" -name dbt_project.yml 2>/dev/null | head -1)" 2>/dev/null)
RULES="$LABO/monitoring/prometheus/rules.yml"
PROM="$LABO/monitoring/prometheus/prometheus.yml"

# cherche "motif" "fichiers..." : affiche fichier:ligne, chemins raccourcis, secrets masqués
cherche() {
  local motif="$1"; shift
  [ $# -eq 0 ] && { echo "   (aucun fichier à analyser)"; return; }
  grep -H -n -i -E "$motif" "$@" 2>/dev/null | sed "s|$LABO/||" | masque | head -40
}
# compte "motif" "fichiers..." : nombre de lignes trouvées
compte() {
  local motif="$1"; shift
  [ $# -eq 0 ] && { echo 0; return; }
  grep -h -i -E "$motif" "$@" 2>/dev/null | wc -l | tr -d ' '
}
# prefect_runs : liste les dernières exécutions de flux si Prefect tourne (port 4200)
prefect_runs() {
  curl -fsS -m 10 -X POST -H 'Content-Type: application/json' \
    -d '{"limit":200,"sort":"START_TIME_DESC"}' \
    http://localhost:4200/api/flow_runs/filter 2>/dev/null
}

echo "=== Vérification du constat L-10 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Services définis dans docker compose ---"
if [ -z "$COMPOSE" ]; then echo "(fichier compose introuvable)"; exit 1; fi
SERVICES=$(cd "$(dirname "$COMPOSE")" && docker compose -f "$COMPOSE" config --services 2>/dev/null)
if [ -z "$SERVICES" ]; then
  # Repli si docker compose n'est pas utilisable : lecture directe du fichier.
  SERVICES=$(awk '/^services:/{s=1;next} s&&/^[^ ]/{s=0} s&&/^  [A-Za-z0-9_-]+:/{gsub(/[ :]/,"");print}' "$COMPOSE")
fi
echo "$SERVICES" | sed 's/^/ - /'
echo "=> $(echo "$SERVICES" | grep -c .) service(s)"
echo

echo "--- 2. Services présents dans la documentation ---"
DOCS=$(find "$LABO" -name '*.md' -not -path '*/node_modules/*' -not -path '*/.venv/*' 2>/dev/null)
ABSENTS=0
for s in $SERVICES; do
  if grep -q -i -w "$s" $DOCS 2>/dev/null; then
    echo " - $s : documenté"
  else
    echo " - $s : ABSENT de la documentation"; ABSENTS=$((ABSENTS+1))
  fi
done
echo

echo "--- 2b. Services présents sur le schéma d'architecture (docs/*.mmd) ---"
SCHEMA=$(find "$LABO/docs" -name '*.mmd' 2>/dev/null)
ABS_SCHEMA=0
if [ -n "$SCHEMA" ]; then
  for s in $SERVICES; do
    if grep -q -i "$s" $SCHEMA; then echo " - $s : sur le schéma"
    else echo " - $s : ABSENT du schéma"; ABS_SCHEMA=$((ABS_SCHEMA+1)); fi
  done
else
  echo "(aucun schéma .mmd trouvé)"
fi
echo

echo "--- 3. Dates de mise à jour ---"
echo "Compose        : $(date -r "$COMPOSE" '+%Y-%m-%d %H:%M')"
for d in $DOCS; do echo "Doc $(echo "$d" | sed "s|$LABO/||") : $(date -r "$d" '+%Y-%m-%d %H:%M')"; done | head -10
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ "$ABS_SCHEMA" -gt 0 ]; then
  echo "=> L-10 CONFIRMÉ SUR LE LABO : $ABS_SCHEMA service(s) du compose manquent sur le"
  echo "   schéma d'architecture (docs/architecture-lab.mmd). Le schéma ne montre"
  echo "   pas tout ce qui tourne, comme la cartographie de 6 mois en production (A2 §6)."
elif [ "$ABSENTS" -gt 0 ]; then
  echo "=> L-10 CONFIRMÉ SUR LE LABO : $ABSENTS service(s) tournent sans être décrits"
  echo "   dans la documentation. La cartographie ne reflète pas tout le système."
else
  echo "=> L-10 NON REPRODUIT SUR LE LABO : tous les services sont documentés."
  echo "   Le constat reste appuyé sur A2 §6 (cartographie réelle de 6 mois)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
