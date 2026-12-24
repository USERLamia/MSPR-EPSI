#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-09
#
# Constat à vérifier :
#   « Alertes prises en charge en 38 min en médiane (objectif 30 min). »
#   Source documentaire : annexe A6 §5
#   Référence : ISO/IEC 27002:2022 8.16 ; 5.26 (réponse aux incidents)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Cherche un Alertmanager dans le labo (service qui envoie les alertes).
#   2. Cherche à qui les alertes sont envoyées (e-mail, Teams, Slack, astreinte).
#   3. Cherche des points de contact dans Grafana.
#   4. Donne une conclusion : sans circuit d'envoi, le délai de prise en charge
#      ne peut même pas être mesuré.
#
# Usage :
#   ./L-09_prise_en_charge_alertes.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-09
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-09}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-09_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-09 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Alertmanager dans le labo ---"
cherche 'alertmanager' "$COMPOSE" "$PROM"
NB_AM=$(compte 'alertmanager' "$COMPOSE" "$PROM")
echo

echo "--- 2. Destinataires des alertes ---"
CONF_AM=$(find "$LABO" -iname '*alertmanager*.y*ml' 2>/dev/null)
cherche 'receiver|email|webhook|slack|teams|pagerduty' $CONF_AM
NB_DEST=$(compte 'receiver|email_configs|webhook_configs' $CONF_AM)
echo

echo "--- 3. Points de contact Grafana ---"
GRAF=$(find "$LABO/monitoring" -path '*grafana*' \( -name '*.y*ml' -o -name '*.json' \) 2>/dev/null)
cherche 'contactPoints|contact_point|notifiers|receivers' $GRAF
NB_GRAF=$(compte 'contactPoints|contact_point|notifiers' $GRAF)
echo

echo "--- 4. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Alertmanager : $NB_AM ; destinataires : $NB_DEST ; contacts Grafana : $NB_GRAF"
if [ "$NB_AM" -eq 0 ] && [ "$NB_GRAF" -eq 0 ]; then
  echo "=> L-09 CONFIRMÉ (circuit absent) : sur le labo, aucune alerte n'est envoyée"
  echo "   à personne. Il n'y a ni prise en charge ni mesure du délai. Le délai de"
  echo "   38 min de la production (A6 §5) ne peut pas être suivi ni amélioré ici."
else
  echo "=> L-09 À INTERPRÉTER : un circuit d'envoi existe ; vérifier qu'il trace"
  echo "   l'heure de prise en charge (acquittement)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
