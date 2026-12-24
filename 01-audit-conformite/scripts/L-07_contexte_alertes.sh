#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat L-07
#
# Constat à vérifier :
#   « Les alertes n'indiquent pas quel flux ou quel reporting est touché. »
#   Source documentaire : annexe A9 §5
#   Référence : ISO/IEC 27002:2022 8.16
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Affiche chaque règle d'alerte avec ses étiquettes (labels) et son message (annotations).
#   2. Cherche si une alerte cite le flux, la source ou le reporting concerné.
#   3. Donne une conclusion.
#
# Usage :
#   ./L-07_contexte_alertes.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/L-07
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Les mots de passe éventuels sont masqués (****).
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/L-07}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/L-07_verification_${HORODATAGE}.txt"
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

echo "=== Vérification du constat L-07 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
[ -d "$LABO" ] || { echo "ERREUR : dossier du labo introuvable. Vérifie le chemin."; exit 1; }
echo "Fichiers de flux trouvés : $(echo "$FLUX" | grep -c . )"
echo
echo "--- 1. Détail des règles d'alerte ---"
if [ -f "$RULES" ]; then
  python3 - "$RULES" <<'PY'
import sys, re
txt = open(sys.argv[1], encoding="utf-8").read()
blocs = re.split(r'\n\s*-\s*alert:', "\n" + txt)[1:]
print("Nombre de règles :", len(blocs))
for b in blocs:
    lignes = b.strip().splitlines()
    print(" - Alerte :", lignes[0].strip())
    for l in lignes[1:]:
        if re.search(r'(severity|summary|description|flow|pipeline|dataset|reporting|job|service)\s*:', l):
            print("     ", l.strip())
PY
else
  echo "(fichier rules.yml introuvable)"
fi
echo

echo "--- 2. Une alerte cite-t-elle le flux ou le reporting ? ---"
M_CTX='flow|pipeline|dataset|reporting|achat|source|F-0[0-9]'
cherche "$M_CTX" "$RULES"
NB_CTX=$(compte "$M_CTX" "$RULES")
echo

echo "--- 3. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
if [ "$NB_CTX" -eq 0 ]; then
  echo "=> L-07 CONFIRMÉ SUR LE LABO : aucune alerte ne dit quel flux ou quel"
  echo "   reporting est touché. La personne d'astreinte doit chercher elle-même."
else
  echo "=> L-07 À INTERPRÉTER : des alertes donnent un contexte (partie 2)."
fi

echo
echo "Preuve enregistrée dans : $SORTIE"
