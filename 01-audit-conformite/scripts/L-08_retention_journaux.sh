#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-08
#
# Constat à vérifier :
#   « Durées de conservation des journaux différentes selon les composants
#     (14 à 90 jours). »
#   Source documentaire : annexe A6 §6 ; A8 §6
#   Référence : ISO/IEC 27002:2022 8.15 ; politique de conservation (A8)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Lit la durée de conservation de Loki (journaux applicatifs).
#   2. Lit la durée de conservation de Prometheus (mesures).
#   3. Lit la taille maximale des journaux Docker.
#   4. Donne une conclusion : durées définies, homogènes, conformes à la politique ?
#
# Usage :
#   ./L-08_retention_journaux.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-08
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-08}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-08_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-08 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Conservation dans Loki ---"
LOKI=$(find "$LABO/monitoring" -iname '*loki*.y*ml' 2>/dev/null)
cherche 'retention|max_look_back|delete' $LOKI
NB_LOKI=$(compte 'retention_period|retention_enabled' $LOKI)
echo

echo "--- 2. Conservation dans Prometheus ---"
cherche 'retention' "$COMPOSE" "$PROM"
NB_PROM=$(compte 'retention' "$COMPOSE" "$PROM")
[ "$NB_PROM" -eq 0 ] && echo "Aucune durée définie : valeur par défaut de Prometheus (15 jours)."
echo

echo "--- 3. Taille des journaux Docker ---"
cherche 'logging:|max-size|max-file|driver:' "$COMPOSE"
NB_DOCKER=$(compte 'max-size|max-file' "$COMPOSE")
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Réglages trouvés : Loki=$NB_LOKI, Prometheus=$NB_PROM, Docker=$NB_DOCKER"
if [ "$NB_LOKI" -eq 0 ] || [ "$NB_PROM" -eq 0 ] || [ "$NB_DOCKER" -eq 0 ]; then
  echo "=> L-08 CONFIRMÉ SUR LE LABO : la durée de conservation n'est pas définie"
  echo "   partout ; chaque composant garde ses journaux selon sa valeur par défaut."
  echo "   Il n'y a pas de règle commune, comme en production (14 à 90 jours, A6 §6)."
else
  echo "=> L-08 À INTERPRÉTER : comparer les durées trouvées entre elles et à la"
  echo "   politique de conservation (A8 §6)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
