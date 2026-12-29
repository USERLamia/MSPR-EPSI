#!/usr/bin/env bash
# Test de reprise PostgreSQL (L4, rejeu du test T-05)
# Scénario : perte du schéma "source" (et donc des vues curated et mart),
# puis restauration depuis une sauvegarde complète faite juste avant.
#
# A lancer depuis le dossier du labo, labo démarré (start-core.sh) :
#   bash test_reprise_pg.sh ~/preuves/L4/T-05_rejeu
#
# Le script ne lit pas et n'affiche pas le fichier .env.

set -euo pipefail

PREUVES="${1:-$HOME/preuves/L4/T-05_rejeu}"
SAUV_DIR="$HOME/sauvegardes"
PG_EXEC="${PG_EXEC-docker compose exec -T postgres}"
DB_USER="${POSTGRES_USER:-culinova}"
DB_NAME="${POSTGRES_DB:-culinova}"

mkdir -p "$PREUVES" "$SAUV_DIR"
CHRONO="$PREUVES/chronologie.txt"
: > "$CHRONO"

sql() { $PG_EXEC psql -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -Atq -c "$1"; }
maintenant() { date +%s.%N; }
heure() { date +%H:%M:%S; }
note() { echo "$(heure)  $*" | tee -a "$CHRONO"; }
duree() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.1f", b-a}'; }

mesures() {
  sql "
  SELECT 'lignes_commande',   count(*)::text FROM source.purchase_order_line
  UNION ALL SELECT 'total_commandes_eur', sum(quantity*unit_price)::numeric(16,2)::text FROM source.purchase_order_line
  UNION ALL SELECT 'fiches_produit', count(*)::text FROM source.product_master
  UNION ALL SELECT 'fournisseurs',   count(*)::text FROM source.sap_supplier
  UNION ALL SELECT 'lignes_vue_achats', count(*)::text FROM mart.v_supplier_spend
  ORDER BY 1;"
}

echo "== Test de reprise PostgreSQL du $(date +%d/%m/%Y) ==" | tee -a "$CHRONO"

# 1. Mesures de référence
note "1. Mesures de référence"
mesures > "$PREUVES/mesures_avant.txt"
cat "$PREUVES/mesures_avant.txt" | tee -a "$CHRONO"

# 2. Sauvegarde complète, copiée hors du dossier du labo
DUMP="$SAUV_DIR/culinova_$(date +%Y%m%d_%H%M%S).dump"
note "2. Sauvegarde complète (pg_dump) vers $DUMP"
t0=$(maintenant)
$PG_EXEC pg_dump -U "$DB_USER" -d "$DB_NAME" -Fc > "$DUMP"
t1=$(maintenant)
T_SAUV=$t1
TAILLE=$(du -h "$DUMP" | cut -f1)
sha256sum "$DUMP" > "$PREUVES/empreinte_sauvegarde.txt"
note "   Sauvegarde terminée en $(duree "$t0" "$t1") s, taille $TAILLE"

# Sécurité : on ne casse rien si la sauvegarde n'est pas lisible
if ! $PG_EXEC pg_restore --list < "$DUMP" > /dev/null; then
  note "ARRET : la sauvegarde n'est pas lisible, aucune suppression faite."
  exit 1
fi
note "   Sauvegarde vérifiée (pg_restore --list OK)"

# 3. Activité après la sauvegarde (preuve du RPO)
sleep 5
sql "INSERT INTO source.purchase_order_line
     (purchase_order_id, line_no, order_date, sap_supplier_id, sap_material_id, quantity, uom, unit_price, currency, site_id)
     VALUES ('PO-RPO-TEST', 1, current_date, 'SUP-TEST', 'MAT-TEST', 1, 'EA', 1.00, 'EUR', 'SITE-TEST');"
note "3. Activité après la sauvegarde : commande PO-RPO-TEST ajoutée"

# 4. Incident simulé
sleep 5
note "4. Incident simulé : DROP SCHEMA source CASCADE"
T_INCIDENT=$(maintenant)
sql "DROP SCHEMA source CASCADE;" 2> "$PREUVES/sortie_incident.txt" || true
note "   Objets supprimés en cascade : $(grep -o 'drop cascades to [0-9a-z ]*' "$PREUVES/sortie_incident.txt" | head -1 || echo 'voir sortie_incident.txt')"

# 5. Détection (faite par le script, pas par une alerte)
if [ -z "$(sql "SELECT to_regclass('mart.v_supplier_spend');")" ]; then
  note "5. Détection : la vue mart.v_supplier_spend n'existe plus"
else
  note "5. Détection : la vue existe encore, incident non constaté"
fi
T_DETECTION=$(maintenant)

# 6. Restauration
note "6. Restauration (pg_restore --clean --if-exists)"
t0=$(maintenant)
set +e
$PG_EXEC pg_restore -U "$DB_USER" -d "$DB_NAME" --clean --if-exists < "$DUMP" 2> "$PREUVES/sortie_restauration.txt"
CODE=$?
set -e
t1=$(maintenant)
note "   Restauration terminée en $(duree "$t0" "$t1") s, code retour $CODE"

# 7. Contrôle d'intégrité
mesures > "$PREUVES/mesures_apres.txt"
diff "$PREUVES/mesures_avant.txt" "$PREUVES/mesures_apres.txt" > "$PREUVES/comparaison.txt" && ECART=0 || ECART=$(grep -c '^<' "$PREUVES/comparaison.txt")
note "7. Contrôle d'intégrité : $ECART différence(s) sur 5 contrôles"

# 8. Reporting de nouveau disponible
DERNIER_MOIS=$(sql "SELECT order_month || ' : ' || sum(spend_eur) || ' EUR' FROM mart.v_supplier_spend GROUP BY order_month ORDER BY order_month DESC LIMIT 1;")
T_DISPO=$(maintenant)
note "8. Reporting disponible : dernier mois $DERNIER_MOIS"

# 9. Preuve du RPO
PERDUE=$(sql "SELECT count(*) FROM source.purchase_order_line WHERE purchase_order_id='PO-RPO-TEST';")
note "9. Commande PO-RPO-TEST après reprise : $PERDUE ligne (0 = perdue, comme attendu)"

echo "" | tee -a "$CHRONO"
note "RESUME"
note "   Incident -> reporting disponible : $(duree "$T_INCIDENT" "$T_DISPO") s"
note "   Incident -> détection            : $(duree "$T_INCIDENT" "$T_DETECTION") s"
note "   Durée de la restauration         : $(duree "$t0" "$t1") s"
note "   Différences d'intégrité           : $ECART sur 5"
note "   Fenêtre de perte (RPO mesuré)     : $(duree "$T_SAUV" "$T_INCIDENT") s entre la fin de la sauvegarde et l'incident"
note "   Commande ajoutée après sauvegarde : $([ "$PERDUE" = 0 ] && echo perdue || echo retrouvée)"
note "   Code retour de la restauration    : $CODE"
echo "Preuves dans : $PREUVES"
