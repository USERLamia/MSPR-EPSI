#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-03
#
# Constat à vérifier :
#   « Reporting Achats à jour avant 5 h 30 seulement 91,5 % des jours
#     (objectif 95 %). »
#   Source documentaire : annexe A6 §5 ; A11 §3
#   Référence : Standard qualité v1.3 (fraîcheur, A8 §4)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche l'heure de lancement prévue des flux (planification).
#   2. Cherche une mesure de fraîcheur dans dbt (freshness, loaded_at_field).
#   3. Cherche une alerte de fraîcheur dans Prometheus.
#   4. Regarde quand les données transformées ont été produites pour la dernière fois.
#   5. Donne une conclusion : sans mesure de fraîcheur, le retard ne peut être ni vu ni évité.
#
# Usage :
#   ./L-03_fraicheur_reporting.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-03
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-03}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-03_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-03 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Heure de lancement prévue des flux (planification) ---"
PLANIF=$(find "$LABO" \( -name '*.py' -o -name '*.y*ml' \) -not -path '*/.venv/*' -not -path '*/target/*' 2>/dev/null)
cherche 'cron|schedule|rrule|\.serve\(|deploy' $FLUX
NB_PLANIF=$(compte 'cron|schedule|rrule|\.serve\(|deploy' $FLUX)
[ "$NB_PLANIF" -eq 0 ] && echo "Aucune planification : les flux du labo se lancent à la main."
echo

echo "--- 2. Mesure de fraîcheur dans dbt ---"
if [ -n "$DBT" ] && [ -d "$DBT" ]; then
  YML=$(find "$DBT" -name '*.yml' -not -path '*/target/*' -not -path '*/dbt_packages/*')
  cherche 'freshness|loaded_at_field|warn_after|error_after' $YML
  NB_FRESH=$(compte 'freshness|loaded_at_field' $YML)
else
  echo "(projet dbt introuvable)"; NB_FRESH=0
fi
echo "=> $NB_FRESH réglage(s) de fraîcheur dans dbt"
echo

echo "--- 3. Alerte de fraîcheur dans Prometheus ---"
cherche 'fresh|stale|last_success|lag|retard' "$RULES"
NB_ALERTE=$(compte 'fresh|stale|last_success|lag|retard' "$RULES")
echo "=> $NB_ALERTE règle(s) de fraîcheur"
echo

echo "--- 4. Dernière production des données transformées ---"
RR=$(find "$LABO" -name run_results.json -path '*target*' 2>/dev/null | head -1)
if [ -n "$RR" ]; then
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("Dernier dbt run :", d["metadata"]["generated_at"])' "$RR"
else
  echo "Aucun résultat dbt (target/run_results.json) : dbt n'a pas encore été lancé sur ce labo."
fi
echo

echo "--- 5. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ "$NB_FRESH" -eq 0 ] && [ "$NB_ALERTE" -eq 0 ]; then
  echo "=> L-03 CONFIRMÉ (moyen de mesure absent) : le labo ne mesure pas la"
  echo "   fraîcheur du reporting et n'alerte pas en cas de retard. Personne ne peut"
  echo "   savoir si les données sont prêtes à 5 h 30. Le taux de 91,5 % vient de A6 §5."
else
  echo "=> L-03 À INTERPRÉTER : une mesure de fraîcheur existe (parties 2-3)."
  echo "   Vérifier son seuil par rapport à l'heure cible (5 h 30, question L-11)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
