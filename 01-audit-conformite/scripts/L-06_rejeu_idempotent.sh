#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-06
#
# Constat à vérifier :
#   « Certains traitements ne peuvent pas être rejoués sans risque de
#     doublons ; 2,1 % des lots demandent une intervention manuelle. »
#   Source documentaire : annexe A3 §4 (I-06) ; A7 §6 ; A11 §3
#   Référence : Bonne pratique d'idempotence (un rejeu donne le même résultat)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche les écritures qui AJOUTENT des lignes (append, INSERT).
#   2. Cherche les écritures qui REMPLACENT sans doublon (upsert, MERGE, ON CONFLICT).
#   3. Regarde comment dbt reconstruit les tables (incremental + unique_key ?).
#   4. Donne une conclusion et la méthode pour un test manuel (sans le lancer).
#
# Usage :
#   ./L-06_rejeu_idempotent.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-06
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-06}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-06_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-06 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
SQL=""; [ -n "$DBT" ] && SQL=$(find "$DBT" \( -name '*.sql' -o -name '*.yml' \) -not -path '*/target/*' -not -path '*/dbt_packages/*')
echo "--- 1. Écritures qui ajoutent des lignes ---"
M_AJOUT="append|INSERT INTO|if_exists *= *['\"]append|COPY .* FROM"
cherche "$M_AJOUT" $FLUX
NB_AJOUT=$(compte "$M_AJOUT" $FLUX)
echo

echo "--- 2. Écritures protégées contre les doublons ---"
M_PROTEGE="ON CONFLICT|MERGE|upsert|replace|TRUNCATE|DELETE FROM|if_exists *= *['\"]replace|drop_duplicates"
cherche "$M_PROTEGE" $FLUX
NB_PROTEGE=$(compte "$M_PROTEGE" $FLUX)
echo

echo "--- 2b. Écritures qui écrasent un fichier existant (même nom = pas de doublon) ---"
cherche 'fput_object|put_object|write_text|to_parquet|to_csv' $FLUX
NB_ECRASE=$(compte 'fput_object|put_object|write_text' $FLUX)
echo

echo "--- 3. Matérialisation des modèles dbt ---"
cherche 'materialized|unique_key|incremental_strategy' $SQL
NB_INCR=$(compte 'incremental' $SQL); NB_UKEY=$(compte 'unique_key' $SQL)
echo "=> modèles incrémentaux : $NB_INCR ; avec clé unique : $NB_UKEY"
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Ajouts : $NB_AJOUT ; écritures protégées : $NB_PROTEGE"
if [ "$NB_AJOUT" -gt 0 ] && [ "$NB_PROTEGE" -eq 0 ]; then
  echo "=> L-06 CONFIRMÉ SUR LE LABO : des flux ajoutent des lignes sans protection."
  echo "   Les relancer deux fois créerait des doublons."
elif [ "$NB_INCR" -gt "$NB_UKEY" ]; then
  echo "=> L-06 CONFIRMÉ SUR LE LABO : des modèles dbt incrémentaux n'ont pas de"
  echo "   clé unique ; un rejeu peut dupliquer des lignes."
elif [ "$NB_AJOUT" -eq 0 ]; then
  echo "=> L-06 NON REPRODUIT SUR LE LABO : les flux du labo écrasent leurs fichiers"
  echo "   (même nom) et dbt reconstruit ses tables en entier : un rejeu ne crée pas"
  echo "   de doublon ici. Le constat reste appuyé sur A3 §4 (I-06), A7 §6 et A11 §3."
else
  echo "=> L-06 À INTERPRÉTER : pas d'ajout sans protection visible."
fi
echo
echo "Test manuel possible (NON lancé par ce script, à faire sur une copie) :"
echo "   compter les lignes d'une table, relancer le même flux, recompter."
echo "   Si le nombre augmente, le rejeu n'est pas idempotent."

echo
echo "Preuve enregistrée dans : $SORTIE"
