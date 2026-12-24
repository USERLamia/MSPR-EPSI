#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-12
#
# Constat à vérifier :
#   « Contrôle de volumétrie F-05 (±30 %) : le traitement se termine avec un
#     simple avertissement. »
#   Source documentaire : annexe A6 §4 (règle MON-06)
#   Référence : ISO/IEC 27002:2022 8.16 ; standard qualité v1.3
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche un comptage de lignes dans les flux (len, count, nombre de lignes).
#   2. Cherche un seuil de variation (30 %, seuil, tolérance).
#   3. Regarde si un écart arrête le flux ou donne un simple avertissement.
#   4. Cherche des tests dbt de volumétrie.
#   5. Donne une conclusion.
#
# Usage :
#   ./L-12_controle_volumetrie.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-12
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-12}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-12_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-12 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Comptage de lignes dans les flux ---"
M_COMPTE='len\(|shape\[0\]|count\(|row_count|nb_lignes|rowcount|volume'
cherche "$M_COMPTE" $FLUX
NB_COMPTE=$(compte "$M_COMPTE" $FLUX)
echo

echo "--- 2. Seuil de variation ---"
M_SEUIL='0\.3|30 ?%|seuil|threshold|tolerance|tolérance|ratio'
cherche "$M_SEUIL" $FLUX
NB_SEUIL=$(compte "$M_SEUIL" $FLUX)
echo

echo "--- 3. Effet d'un écart : arrêt ou avertissement ? ---"
FICHIERS_VOL=$(grep -l -i -E "$M_COMPTE" $FLUX 2>/dev/null)
echo "Arrêts (raise) dans ces fichiers :";        cherche 'raise |Failed\(' $FICHIERS_VOL
echo "Avertissements dans ces fichiers :";        cherche 'warn' $FICHIERS_VOL
NB_BLOQUE=$(compte 'raise |Failed\(' $FICHIERS_VOL)
echo

echo "--- 4. Tests dbt de volumétrie ---"
YML=""; [ -n "$DBT" ] && YML=$(find "$DBT" \( -name '*.yml' -o -name '*.sql' \) -not -path '*/target/*' -not -path '*/dbt_packages/*')
cherche 'row_count|equal_rowcount|expression_is_true|recency|volume' $YML
echo

echo "--- 5. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Comptages : $NB_COMPTE ; seuils : $NB_SEUIL ; arrêts : $NB_BLOQUE"
if [ "$NB_COMPTE" -eq 0 ] || [ "$NB_SEUIL" -eq 0 ]; then
  echo "=> L-12 CONFIRMÉ SUR LE LABO (contrôle absent) : aucun contrôle de volumétrie"
  echo "   avec seuil. Une baisse anormale du nombre de lignes passerait sans bruit."
elif [ "$NB_BLOQUE" -eq 0 ]; then
  echo "=> L-12 CONFIRMÉ SUR LE LABO : le contrôle de volumétrie existe mais ne fait"
  echo "   qu'avertir ; le traitement continue, comme MON-06 en production (A6 §4)."
else
  echo "=> L-12 À INTERPRÉTER : un écart peut arrêter le flux (partie 3)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
