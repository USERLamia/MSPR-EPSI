#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-02
#
# Constat à vérifier :
#   « Jobs critiques réussis sans relance manuelle : 96,8 % (objectif 98 %). »
#   Source documentaire : annexe A6 §5 ; A11 §3
#   Référence : Objectif d'exploitation (A6 §5)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Regarde si les flux ont des relances automatiques (retries).
#   2. Si Prefect tourne, calcule le taux de réussite des exécutions.
#   3. Regarde si une alerte prévient en cas d'échec d'un job.
#   4. Donne une conclusion.
#
# Usage :
#   ./L-02_taux_reussite_jobs.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-02
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-02}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-02_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-02 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Relances automatiques configurées dans les flux ---"
cherche 'retries *=|retry_delay' $FLUX
NB_RETRY=$(compte 'retries *=' $FLUX)
echo "=> $NB_RETRY réglage(s) de relance automatique"
echo

echo "--- 2. Taux de réussite des exécutions (Prefect, en direct) ---"
RUNS=$(prefect_runs)
TAUX=""
if [ -n "$RUNS" ]; then
  TAUX=$(echo "$RUNS" | python3 -c 'import json,sys,collections
runs=[r for r in json.load(sys.stdin) if r.get("state_type") in ("COMPLETED","FAILED","CRASHED","CANCELLED")]
c=collections.Counter(r["state_type"] for r in runs)
for k,v in c.items(): print("   ", k, ":", v, file=sys.stderr)
print(round(100*c["COMPLETED"]/len(runs),1) if runs else "")')
  echo "Taux de réussite : ${TAUX:-aucune exécution terminée} %"
else
  echo "Prefect ne répond pas sur localhost:4200 (profil orchestration non démarré)."
fi
echo

echo "--- 3. Alerte en cas d'échec d'un job ? ---"
cherche 'fail|error|crash' "$RULES"
NB_ALERTE=$(compte 'fail|error|crash' "$RULES")
[ "$NB_ALERTE" -eq 0 ] && echo "Aucune règle d'alerte sur les échecs de jobs."
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ -n "$TAUX" ] && python3 -c "import sys; sys.exit(0 if float('$TAUX')<98 else 1)" 2>/dev/null; then
  echo "=> L-02 CONFIRMÉ SUR LE LABO : taux de réussite $TAUX % < objectif 98 %."
elif [ -n "$TAUX" ]; then
  echo "=> L-02 NON REPRODUIT : taux de réussite $TAUX % (≥ 98 %) sur le labo."
  echo "   Le chiffre de 96,8 % reste celui de la production (annexe A6 §5)."
else
  echo "=> L-02 NON MESURABLE SUR LE LABO (pas d'exécutions). Constat appuyé sur A6 §5."
fi
[ "$NB_ALERTE" -eq 0 ] && echo "   Aggravant : aucun échec de job ne déclenche d'alerte."

echo
echo "Preuve enregistrée dans : $SORTIE"
