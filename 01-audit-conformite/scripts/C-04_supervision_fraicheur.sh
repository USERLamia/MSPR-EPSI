#!/usr/bin/env bash
# =============================================================================
# MSPR TPRE813 – CULINOVA Data Trust
# Audit – Carte 1.4 (architecture, flux, supervision) – Constat C-04
#
# Constat à vérifier :
#   « Aucune alerte ne prévient quand le reporting Achats n'est pas à jour. »
#   Source documentaire : annexe A6 §4 (règle MON-05 sans notification) et
#   incident INC-26-0918 (tableaux Achats à jour à 13 h 42 seulement).
#   Référence : ISO/IEC 27002:2022, mesure 8.16 (activités de surveillance).
#
# Ce que fait le script (lecture seule, ne modifie rien dans le labo) :
#   1. Liste les fichiers de supervision du labo.
#   2. Liste toutes les règles d'alerte Prometheus déclarées.
#   3. Cherche une règle liée à la fraîcheur des données ou aux flux.
#   4. Vérifie si les alertes sont envoyées à quelqu'un (Alertmanager).
#   5. Si la supervision tourne, interroge Prometheus en direct.
#   6. Regarde ce que montrent les tableaux de bord Grafana.
#   7. Donne une conclusion : CONFIRMÉ ou NON REPRODUIT.
#
# Usage :
#   ./C-04_supervision_fraicheur.sh [dossier_du_labo] [dossier_de_preuves]
# Par défaut :
#   labo    = ~/CULINOVA/culinova-mspr-lab-distribution-v1
#   preuves = ~/Bureau/mspr/preuves/audit/C-04
#
# Le résultat est affiché à l'écran ET enregistré dans un fichier daté
# du dossier de preuves. Aucun mot de passe n'est lu ni affiché.
# =============================================================================

set -u   # erreur si une variable n'est pas définie (pas de -e : un grep
         # qui ne trouve rien est un résultat normal, pas une erreur)

LABO="${1:-$HOME/CULINOVA/culinova-mspr-lab-distribution-v1}"
PREUVES="${2:-$HOME/Bureau/mspr/preuves/audit/C-04}"
HORODATAGE="$(date '+%Y-%m-%d_%H-%M')"
SORTIE="$PREUVES/C-04_verification_${HORODATAGE}.txt"

mkdir -p "$PREUVES"

# Tout ce qui suit est envoyé à la fois à l'écran et dans le fichier de preuve.
exec > >(tee "$SORTIE") 2>&1

echo "=== Vérification du constat C-04 – $(date '+%Y-%m-%d %H:%M') ==="
echo "Dossier du labo : $LABO"
echo

if [ ! -d "$LABO/monitoring" ]; then
  echo "ERREUR : dossier $LABO/monitoring introuvable. Vérifie le chemin du labo."
  exit 1
fi

RULES="$LABO/monitoring/prometheus/rules.yml"
PROM="$LABO/monitoring/prometheus/prometheus.yml"

# -----------------------------------------------------------------------------
# 1. Fichiers de supervision présents dans le labo
# -----------------------------------------------------------------------------
echo "--- 1. Fichiers de supervision ---"
find "$LABO/monitoring" -type f | sed "s|$LABO/||" | sort
echo

# -----------------------------------------------------------------------------
# 2. Règles d'alerte déclarées dans Prometheus (nom + condition)
# -----------------------------------------------------------------------------
echo "--- 2. Règles d'alerte Prometheus déclarées ---"
NB_REGLES=$(grep -c -E '^\s*-\s*alert:' "$RULES" 2>/dev/null || true)
echo "Nombre de règles d'alerte : ${NB_REGLES:-0}"
grep -n -E 'alert:|expr:' "$RULES" 2>/dev/null || echo "(aucune règle trouvée)"
echo

# -----------------------------------------------------------------------------
# 3. Existe-t-il une règle sur la fraîcheur des données ou sur les flux ?
#    On cherche des mots typiques : fraîcheur, dernière exécution, échec de
#    flow/pipeline, Prefect, dbt, retard...
# -----------------------------------------------------------------------------
echo "--- 3. Règle liée à la fraîcheur des données ou aux flux ? ---"
MOTS='fresh|fraich|stale|last_success|last_run|lag|delay|retard|flow|pipeline|prefect|dbt|ingest|achat|reporting'
if grep -n -i -E "$MOTS" "$RULES" >/dev/null 2>&1; then
  REGLE_FRAICHEUR="oui"
  echo "Règle(s) trouvée(s) :"
  grep -n -i -E "$MOTS" "$RULES"
else
  REGLE_FRAICHEUR="non"
  echo "Aucune règle ne porte sur la fraîcheur des données ni sur les flux."
fi
echo

# -----------------------------------------------------------------------------
# 4. Les alertes sont-elles envoyées à quelqu'un ?
#    Prometheus ne prévient personne tout seul : il faut une section
#    « alerting » qui pointe vers un Alertmanager (e-mail, Teams, etc.).
# -----------------------------------------------------------------------------
echo "--- 4. Envoi des alertes (Alertmanager) ---"
if grep -n -E '^\s*alerting:|alertmanagers:' "$PROM" >/dev/null 2>&1; then
  NOTIFICATION="oui"
  grep -n -A5 -E '^\s*alerting:' "$PROM"
else
  NOTIFICATION="non"
  echo "Aucune section « alerting » : les alertes ne sont envoyées à personne."
fi
echo

# -----------------------------------------------------------------------------
# 5. Vérification en direct (seulement si l'observabilité est démarrée)
#    Pour la démarrer : ./scripts/start-observability.sh
# -----------------------------------------------------------------------------
echo "--- 5. Vérification en direct auprès de Prometheus ---"
if curl -fsS -m 5 http://localhost:9090/-/ready >/dev/null 2>&1; then
  echo "Prometheus répond sur localhost:9090."
  echo "Règles réellement chargées :"
  curl -fsS -m 10 http://localhost:9090/api/v1/rules \
    | python3 -c 'import json,sys
d=json.load(sys.stdin)
for g in d["data"]["groups"]:
    for r in g["rules"]:
        print(" -", r.get("name"), "| état :", r.get("state","-"), "|", r.get("query"))' \
    || echo "(lecture impossible)"
  echo "Alertmanagers connus :"
  curl -fsS -m 10 http://localhost:9090/api/v1/alertmanagers \
    | python3 -c 'import json,sys
d=json.load(sys.stdin)["data"]["activeAlertmanagers"]
print(" ", len(d), "Alertmanager actif" if len(d)<=1 else "Alertmanagers actifs")' \
    || echo "(lecture impossible)"
else
  echo "Prometheus ne répond pas : supervision non démarrée."
  echo "Pour compléter la preuve : ./scripts/start-observability.sh puis relancer ce script."
fi
echo

# -----------------------------------------------------------------------------
# 6. Ce que montrent les tableaux de bord Grafana
#    On liste les requêtes (« expr ») de chaque tableau de bord.
# -----------------------------------------------------------------------------
echo "--- 6. Mesures affichées dans les tableaux de bord Grafana ---"
for f in "$LABO"/monitoring/grafana/dashboards/*.json; do
  [ -e "$f" ] || continue
  echo "Tableau de bord : $(basename "$f")"
  grep -o '"expr": *"[^"]*' "$f" | sed 's/"expr": *"/   - /'
done
echo

# -----------------------------------------------------------------------------
# 7. Conclusion
# -----------------------------------------------------------------------------
echo "--- 7. Conclusion ---"
echo "Date de la vérification : $(date "+%d/%m/%Y à %H:%M")"
echo "Règles d'alerte au total          : ${NB_REGLES:-0}"
echo "Règle sur la fraîcheur des données : $REGLE_FRAICHEUR"
echo "Alertes envoyées à quelqu'un      : $NOTIFICATION"
if [ "$REGLE_FRAICHEUR" = "non" ]; then
  echo "=> C-04 CONFIRMÉ SUR LE LABO : aucune alerte ne signale un reporting"
  echo "   ou un flux de données en retard. Un incident comme INC-26-0918"
  echo "   (A6) passerait inaperçu jusqu'à ce qu'un utilisateur le signale."
else
  echo "=> C-04 NON REPRODUIT : une règle de fraîcheur existe (voir partie 3)."
  echo "   Vérifier qu'elle couvre bien le reporting Achats et qu'elle notifie."
fi
echo
echo "Preuve enregistrée dans : $SORTIE"
