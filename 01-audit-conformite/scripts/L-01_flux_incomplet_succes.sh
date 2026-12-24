#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-01
#
# Constat à vérifier :
#   « Le flux SAP se déclare réussi alors que les factures du jour manquent
#     (statut SucceededWithWarnings), sans blocage ni alerte. »
#   Source documentaire : annexe A6 §2-3 (journal du 18/09, 03:10-03:11 : dataset=sap_invoice
#   status=MISSING)
#   Référence : ISO/IEC 27002:2022 8.16 ; standard qualité v1.3 (complétude, A8 §4)
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Liste les flux Prefect du labo.
#   2. Cherche les contrôles de complétude (fichier attendu, données manquantes).
#   3. Regarde si un manque ARRÊTE le flux (raise, échec) ou donne un simple avertissement.
#   4. Regarde les tests dbt et leur gravité (error ou warn).
#   5. Si Prefect tourne, affiche l'état des dernières exécutions.
#   6. Donne une conclusion.
#
# Usage :
#   ./L-01_flux_incomplet_succes.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-01
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-01}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-01_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-01 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Flux Prefect du labo ---"
echo "$FLUX" | sed "s|$LABO/||" | grep . || echo "(aucun flux trouvé)"
echo

echo "--- 2. Contrôles de complétude (données attendues / manquantes) ---"
M_COMPLET='missing|manquant|complet|expected|attendu|path\.exists|is_file|FileNotFound|row_count'
cherche "$M_COMPLET" $FLUX
NB_COMPLET=$(compte "$M_COMPLET" $FLUX)
echo "=> $NB_COMPLET ligne(s) de contrôle de complétude"
echo

echo "--- 3. Un manque arrête-t-il le flux ? ---"
M_BLOQUE='raise |Failed\(|sys\.exit|return_state|State\(|fail\('
M_AVERTIT='warn|warning'
echo "Lignes qui ARRÊTENT le flux (raise, échec) :"
cherche "$M_BLOQUE" $FLUX
echo "Lignes qui donnent un simple AVERTISSEMENT :"
cherche "$M_AVERTIT" $FLUX
NB_BLOQUE=$(compte "$M_BLOQUE" $FLUX)
NB_AVERTIT=$(compte "$M_AVERTIT" $FLUX)
echo "=> $NB_BLOQUE blocage(s), $NB_AVERTIT avertissement(s)"
echo

echo "--- 3b. Ce que montrent les journaux fournis avec le labo (logs/) ---"
echo "Lignes de complétude et statut final des exécutions :"
cherche 'completeness|MISSING|status=' "$LABO"/logs/*.log
NB_LOG_MANQUE=$(compte 'status=MISSING' "$LABO"/logs/*.log)
NB_LOG_SUCCES=$(compte 'status=Succeeded' "$LABO"/logs/*.log)
echo "=> $NB_LOG_MANQUE donnée(s) manquante(s) signalée(s) ; $NB_LOG_SUCCES exécution(s) terminée(s) « réussie(s) »"
echo

echo "--- 4. Tests dbt (contrôles sur les données transformées) ---"
if [ -n "$DBT" ] && [ -d "$DBT" ]; then
  YML=$(find "$DBT" -name '*.yml' -not -path '*/target/*' -not -path '*/dbt_packages/*')
  echo "Tests déclarés (not_null, unique, relationships, accepted_values) : $(compte 'not_null|unique|relationships|accepted_values' $YML)"
  echo "Tests réglés en simple avertissement (severity: warn) : $(compte 'severity: *warn' $YML)"
  cherche 'severity' $YML
else
  echo "(projet dbt introuvable)"
fi
echo

echo "--- 5. Dernières exécutions des flux (Prefect, en direct) ---"
RUNS=$(prefect_runs)
if [ -n "$RUNS" ]; then
  echo "$RUNS" | python3 -c 'import json,sys
runs=json.load(sys.stdin)
for r in runs[:15]:
    print(" -", (r.get("start_time") or "")[:16], "|", r.get("name"), "|", r.get("state_type"), "|", r.get("state_name"))'
else
  echo "Prefect ne répond pas sur localhost:4200 (profil orchestration non démarré)."
fi
echo

echo "--- 6. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ "$NB_LOG_MANQUE" -gt 0 ] && [ "$NB_LOG_SUCCES" -gt 0 ]; then
  echo "=> L-01 CONFIRMÉ SUR LE LABO : le journal logs/pipeline_f01.log montre une"
  echo "   donnée manquante (status=MISSING) puis une fin « SucceededWithWarnings »."
  [ "$NB_COMPLET" -eq 0 ] && echo "   Et aucun flux du labo ne vérifie que les données attendues sont arrivées."
  [ "$NB_COMPLET" -gt 0 ] && [ "$NB_BLOQUE" -eq 0 ] && echo "   Et les contrôles du labo n'arrêtent jamais le flux."
elif [ "$NB_COMPLET" -eq 0 ]; then
  echo "=> L-01 CONFIRMÉ SUR LE LABO : aucun flux ne vérifie que les données"
  echo "   attendues sont bien arrivées. Un fichier manquant passerait sans bruit."
elif [ "$NB_BLOQUE" -eq 0 ]; then
  echo "=> L-01 CONFIRMÉ SUR LE LABO : des contrôles de complétude existent, mais"
  echo "   aucun n'arrête le flux. Le flux finit « réussi » même s'il manque des données."
else
  echo "=> L-01 À INTERPRÉTER : il existe des blocages (partie 3). Lire les lignes"
  echo "   pour vérifier qu'ils portent bien sur les données manquantes."
fi
echo "Rappel : le chiffre réel (journal du 18/09) vient de l'annexe A6 §2-3."

echo
echo "Preuve enregistrée dans : $SORTIE"
