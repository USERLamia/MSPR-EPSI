#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-05
#
# Constat à vérifier :
#   « Pas d'identifiant commun pour suivre une donnée de la source jusqu'à
#     la BI. »
#   Source documentaire : annexe A6 §6
#   Référence : ISO/IEC 27002:2022 8.15 (journalisation) ; traçabilité (A8 §1)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche un identifiant d'exécution ou de lot dans les flux (run_id, batch_id...).
#   2. Cherche ce même identifiant dans les modèles dbt et dans l'API.
#   3. Regarde les colonnes des fichiers sources.
#   4. Donne une conclusion.
#
# Usage :
#   ./L-05_identifiant_bout_en_bout.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-05
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-05}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-05_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-05 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
M_ID='run_id|batch_id|correlation|trace_id|lineage|ingestion_id|flow_run|_loaded_at|load_id|lot_id'
echo "--- 1. Identifiant d'exécution dans les flux ---"
cherche "$M_ID" $FLUX
NB_FLUX=$(compte "$M_ID" $FLUX)
echo

echo "--- 2. Identifiant dans les modèles dbt et dans l'API ---"
SQL=""; [ -n "$DBT" ] && SQL=$(find "$DBT" -name '*.sql' -not -path '*/target/*' -not -path '*/dbt_packages/*')
API=$(find "$LABO" -path '*api*' -name '*.py' -not -path '*/.venv/*' 2>/dev/null)
echo "Modèles dbt :"; cherche "$M_ID" $SQL
echo "API :";         cherche "$M_ID|request_id|x-request-id" $API
NB_DBT=$(compte "$M_ID" $SQL)
NB_API=$(compte "$M_ID|request_id|x-request-id" $API)
echo

echo "--- 3. Colonnes des fichiers sources ---"
for f in "$LABO"/datasets/source/*.csv; do
  [ -e "$f" ] || continue
  echo " - $(basename "$f") : $(head -1 "$f")"
done
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Identifiant trouvé : flux=$NB_FLUX, dbt=$NB_DBT, API=$NB_API"
if [ "$NB_DBT" -eq 0 ] || [ "$NB_API" -eq 0 ]; then
  echo "=> L-05 CONFIRMÉ SUR LE LABO : aucun identifiant ne suit la donnée jusqu'au"
  echo "   bout. Si un chiffre est faux dans le reporting, on ne peut pas remonter"
  echo "   à l'exécution ni au fichier qui l'a produit."
else
  echo "=> L-05 À INTERPRÉTER : un identifiant existe à chaque étape ; vérifier"
  echo "   que c'est bien le même (parties 1-2)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
