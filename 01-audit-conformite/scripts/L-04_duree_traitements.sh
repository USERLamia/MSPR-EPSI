#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-04
#
# Constat à vérifier :
#   « Durées des traitements au-delà des objectifs : F-05 à 52 min en P95
#     (objectif 45 min) ; F-01 jusqu'à 132 min. »
#   Source documentaire : annexe A6 §5 ; A11 §3
#   Référence : Objectif d'exploitation (A6 §5)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche une durée maximale (timeout) dans les flux.
#   2. Cherche une alerte sur la durée des traitements.
#   3. Si Prefect tourne, affiche la durée des dernières exécutions.
#   4. Donne une conclusion.
#
# Usage :
#   ./L-04_duree_traitements.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-04
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-04}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-04_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-04 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Durée maximale (timeout) prévue dans les flux ---"
echo "Durée maximale d'un flux ou d'une tâche (timeout_seconds) :"
cherche 'timeout_seconds' $FLUX
NB_TIMEOUT=$(compte 'timeout_seconds' $FLUX)
echo "Pour information, délais d'attente de requêtes (pas une durée de traitement) :"
cherche 'timeout *=' $FLUX
echo "=> $NB_TIMEOUT réglage(s) de durée maximale"
echo

echo "--- 2. Alerte sur la durée des traitements ---"
cherche 'duration|durée|seconds|runtime|latency' "$RULES"
NB_ALERTE=$(compte 'duration|durée|runtime' "$RULES")
echo "=> $NB_ALERTE règle(s) sur la durée"
echo

echo "--- 3. Durée des dernières exécutions (Prefect, en direct) ---"
RUNS=$(prefect_runs)
if [ -n "$RUNS" ]; then
  echo "$RUNS" | python3 -c 'import json,sys
runs=[r for r in json.load(sys.stdin) if r.get("total_run_time")]
for r in runs[:15]:
    print(" -", r.get("name"), "|", r.get("state_type"), "|", round(r["total_run_time"]/60,1), "min")
if runs:
    d=sorted(r["total_run_time"]/60 for r in runs)
    print("   Durée max :", round(d[-1],1), "min ; médiane :", round(d[len(d)//2],1), "min")'
else
  echo "Prefect ne répond pas sur localhost:4200 (profil orchestration non démarré)."
fi
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ "$NB_TIMEOUT" -eq 0 ] && [ "$NB_ALERTE" -eq 0 ]; then
  echo "=> L-04 CONFIRMÉ (moyen de contrôle absent) : aucune durée maximale et"
  echo "   aucune alerte. Un traitement trop long (132 min pour F-01, A6 §5)"
  echo "   n'est ni arrêté ni signalé."
else
  echo "=> L-04 À INTERPRÉTER : un contrôle de durée existe (parties 1-2) ;"
  echo "   comparer sa valeur à l'objectif de 45 min."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
