-- Contrôles des règles du L3 (gouvernance des données, usage U1)
-- MSPR TPRE813, CULINOVA Data Trust
--
-- Ce script ne modifie rien : il ne fait que des lectures (SELECT).
-- Il lit les tables du schéma source et la vue curated.v_product_reconciliation,
-- créées par le kit au premier démarrage de PostgreSQL.
--
-- Lancement depuis le dossier du labo, dans la VM :
--   docker compose exec -T postgres psql -U culinova -d culinova < controles_regles_l3.sql
--
-- Liste contrôlée des allergènes utilisée pour RQ-05 : celle du Product Master du kit
-- (EGG, GLUTEN, MILK, NUTS, SOY, NONE).

\pset pager off
\echo '=== Contrôles des règles du L3 ==='
SELECT now()::timestamp(0) AS execute_le;

WITH
pm AS (SELECT * FROM source.product_master),

r01 AS (
  SELECT 'RQ-01' AS regle, 'product_master_id unique' AS libelle,
         count(*) || ' fiches pour ' || count(DISTINCT product_master_id) || ' identifiants' AS mesure,
         '100 %' AS seuil,
         CASE WHEN count(*) = count(DISTINCT product_master_id) THEN 'Respecté' ELSE 'Non respecté' END AS verdict
  FROM pm
),

r02 AS (
  SELECT 'RQ-02', 'Fiche active avec catégorie et unité valides',
         count(*) FILTER (WHERE coalesce(category, '') <> '' AND uom IN ('EA', 'KG', 'L'))
           || ' sur ' || count(*) || ' fiches actives',
         '>= 99,5 %',
         CASE WHEN count(*) FILTER (WHERE coalesce(category, '') <> '' AND uom IN ('EA', 'KG', 'L'))
                   >= 0.995 * count(*) THEN 'Respecté' ELSE 'Non respecté' END
  FROM pm WHERE active_flag
),

r03 AS (
  SELECT 'RQ-03', 'Fiche active rattachée à un article SAP',
         count(*) FILTER (WHERE s.sap_material_id IS NOT NULL) || ' sur ' || count(*) || ' ('
           || round(100.0 * count(*) FILTER (WHERE s.sap_material_id IS NOT NULL) / count(*), 2) || ' %)',
         '>= 98 %',
         CASE WHEN count(*) FILTER (WHERE s.sap_material_id IS NOT NULL) >= 0.98 * count(*)
              THEN 'Respecté' ELSE 'Non respecté' END
  FROM pm LEFT JOIN source.sap_material s USING (sap_material_id)
  WHERE pm.active_flag
),

r04 AS (
  SELECT 'RQ-04', 'Même conditionnement dans Product Master, SAP et SupplierHub',
         count(*) FILTER (WHERE master_pack <> sap_pack) || ' écart(s) avec SAP, '
           || count(*) FILTER (WHERE supplier_pack IS NOT NULL AND master_pack <> supplier_pack)
           || ' écart(s) avec SupplierHub',
         '0 écart',
         CASE WHEN count(*) FILTER (WHERE master_pack <> sap_pack
                                       OR (supplier_pack IS NOT NULL AND master_pack <> supplier_pack)) = 0
              THEN 'Respecté' ELSE 'Non respecté' END
  FROM curated.v_product_reconciliation
),

r05 AS (
  SELECT 'RQ-05', 'Allergènes issus de la liste contrôlée (catalogue SupplierHub)',
         count(*) FILTER (WHERE upper(allergens) NOT IN ('EGG', 'GLUTEN', 'MILK', 'NUTS', 'SOY', 'NONE'))
           || ' ligne(s) hors liste sur ' || count(*),
         '0 ligne hors liste',
         CASE WHEN count(*) FILTER (WHERE upper(allergens) NOT IN ('EGG', 'GLUTEN', 'MILK', 'NUTS', 'SOY', 'NONE')) = 0
              THEN 'Respecté' ELSE 'Non respecté' END
  FROM source.supplierhub_catalog
),

r06 AS (
  SELECT 'RQ-06', 'Produit actif rattaché à un fournisseur actif',
         count(*) || ' produit(s) actif(s) chez un fournisseur inactif',
         '0 écart',
         CASE WHEN count(*) = 0 THEN 'Respecté' ELSE 'Non respecté' END
  FROM pm JOIN source.sap_supplier s USING (sap_supplier_id)
  WHERE pm.active_flag AND NOT s.active_flag
),

r07 AS (
  SELECT 'RQ-07', 'Contacts des fournisseurs inactifs',
         count(*) FILTER (WHERE NOT active_flag AND coalesce(contact_email, '') <> '')
           || ' fournisseur(s) inactif(s) avec un contact ; '
           || count(*) FILTER (WHERE contact_email ~ '^[a-z]+\.[a-z]+@|^[a-z]\.[a-z]+@')
           || ' adresse(s) nominative(s) dans SAP',
         '0 copie',
         'À examiner avec la DPO'
  FROM source.sap_supplier
),

r08 AS (
  SELECT 'RQ-08', 'Chaque ligne porte son identifiant de lot et sa source',
         'Aucune colonne d''identifiant de lot dans les tables (constat C-31)',
         '100 %',
         'Non mesurable sur le labo'
),

integrite AS (
  SELECT 'Intégrité', 'Ligne de commande rattachée à un article SAP',
         count(*) FILTER (WHERE s.sap_material_id IS NULL) || ' ligne(s) orpheline(s) sur ' || count(*),
         '0',
         CASE WHEN count(*) FILTER (WHERE s.sap_material_id IS NULL) = 0 THEN 'Respecté' ELSE 'Non respecté' END
  FROM source.purchase_order_line p LEFT JOIN source.sap_material s USING (sap_material_id)
)

SELECT * FROM r01 UNION ALL SELECT * FROM r02 UNION ALL SELECT * FROM r03
UNION ALL SELECT * FROM r04 UNION ALL SELECT * FROM r05 UNION ALL SELECT * FROM r06
UNION ALL SELECT * FROM r07 UNION ALL SELECT * FROM r08 UNION ALL SELECT * FROM integrite;

\echo ''
\echo '=== Détail RQ-01 : identifiants en double ==='
SELECT product_master_id, product_name, gtin
FROM source.product_master
WHERE product_master_id IN (SELECT product_master_id FROM source.product_master
                            GROUP BY 1 HAVING count(*) > 1)
ORDER BY 1, 2;

\echo ''
\echo '=== Détail RQ-04 : cas du yaourt (annexe A4) ==='
SELECT product_master_id, master_name, master_pack, sap_pack, supplier_pack
FROM curated.v_product_reconciliation
WHERE master_name ILIKE '%yaourt%';

\echo ''
\echo '=== Détail RQ-05 : valeurs hors liste dans le catalogue ==='
SELECT supplierhub_id, product_name, allergens
FROM source.supplierhub_catalog
WHERE upper(allergens) NOT IN ('EGG', 'GLUTEN', 'MILK', 'NUTS', 'SOY', 'NONE')
ORDER BY 1;
