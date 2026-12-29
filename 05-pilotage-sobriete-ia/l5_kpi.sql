-- L5 : indicateurs de pilotage calculés sur le labo (test T-07)
-- Crée deux vues dans un schéma "pilotage", recalculées à chaque lecture.
-- Ne modifie aucune donnée des schémas source, curated et mart.
-- Lancement (depuis le dossier du labo) :
--   docker compose exec -T postgres psql -U culinova -d culinova < preuves/L5/l5_kpi.sql

\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS pilotage;

-- 1. Indicateurs de qualité des données et de PREVIA
CREATE OR REPLACE VIEW pilotage.v_kpi_labo AS
WITH pm AS (SELECT * FROM source.product_master),
pm_actif AS (SELECT * FROM pm WHERE active_flag),
pr AS (
  SELECT *, abs(recommended_servings - actual_servings)::numeric / nullif(actual_servings, 0) AS erreur,
         (actual_servings BETWEEN lower_bound AND upper_bound) AS dans_intervalle
  FROM source.previa_predictions)
SELECT * FROM (
  SELECT 1 AS ordre, 'Qualité des données' AS famille, 'RQ-01 Identifiant produit unique' AS indicateur,
         round(100.0 * count(DISTINCT product_master_id) / count(*), 2) AS valeur, '%' AS unite,
         100::numeric AS cible, 'max' AS sens FROM pm
  UNION ALL
  SELECT 2, 'Qualité des données', 'RQ-03 Fiches actives rattachées à un article SAP',
         round(100.0 * count(*) FILTER (WHERE s.sap_material_id IS NOT NULL) / count(*), 2), '%', 98, 'max'
  FROM pm_actif p LEFT JOIN source.sap_material s USING (sap_material_id)
  UNION ALL
  SELECT 3, 'Qualité des données', 'RQ-05 Lignes avec allergènes hors liste',
         count(*), 'lignes', 0, 'min'
  FROM source.supplierhub_catalog
  WHERE upper(coalesce(allergens, '')) NOT IN ('EGG','GLUTEN','MILK','NUTS','SOY','NONE')
  UNION ALL
  SELECT 4, 'Qualité des données', 'RQ-06 Produits actifs chez un fournisseur inactif',
         count(*), 'produits', 0, 'min'
  FROM pm_actif p JOIN source.sap_supplier f USING (sap_supplier_id)
  WHERE NOT f.active_flag
  UNION ALL
  SELECT 5, 'Qualité des données', 'RQ-09 Jours de commandes présents',
         round(100.0 * count(DISTINCT order_date) / (max(order_date) - min(order_date) + 1), 2), '%', 100, 'max'
  FROM source.purchase_order_line
  UNION ALL
  SELECT 6, 'PREVIA', 'Erreur médiane des recommandations',
         round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY erreur)::numeric, 1), '%', NULL, 'min' FROM pr
  UNION ALL
  SELECT 7, 'PREVIA', 'Réel dans l''intervalle annoncé',
         round(100.0 * avg(dans_intervalle::int), 1), '%', NULL, 'max' FROM pr
  UNION ALL
  SELECT 8, 'PREVIA', 'Recommandations acceptées sans changement',
         round(100.0 * avg((decision = 'ACCEPTED')::int), 1), '%', NULL, 'info' FROM pr
  UNION ALL
  SELECT 9, 'PREVIA', 'Ajustements ou refus sans motif',
         round(100.0 * count(*) FILTER (WHERE decision <> 'ACCEPTED' AND coalesce(reason, '') = '')
               / nullif(count(*) FILTER (WHERE decision <> 'ACCEPTED'), 0), 1), '%', 0, 'min' FROM pr
) k ORDER BY ordre;

-- 2. PREVIA par segment (type de site et fraîcheur des données)
CREATE OR REPLACE VIEW pilotage.v_previa_segments AS
WITH pr AS (
  SELECT *, abs(recommended_servings - actual_servings)::numeric / nullif(actual_servings, 0) AS erreur,
         (actual_servings BETWEEN lower_bound AND upper_bound) AS dans_intervalle
  FROM source.previa_predictions)
SELECT 'Type de site' AS axe, site_type AS segment, count(*) AS predictions,
       round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY erreur)::numeric, 1) AS erreur_mediane_pct,
       round(100.0 * avg(dans_intervalle::int), 1) AS dans_intervalle_pct,
       round(100.0 * avg((decision = 'ACCEPTED')::int), 1) AS acceptees_pct
FROM pr GROUP BY site_type
UNION ALL
SELECT 'Fraîcheur des données', CASE WHEN data_freshness_minutes > 360 THEN 'Plus de 6 h' ELSE '6 h ou moins' END,
       count(*), round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY erreur)::numeric, 1),
       round(100.0 * avg(dans_intervalle::int), 1), round(100.0 * avg((decision = 'ACCEPTED')::int), 1)
FROM pr GROUP BY 2
UNION ALL
SELECT 'Ensemble', 'Tous les sites', count(*), round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY erreur)::numeric, 1),
       round(100.0 * avg(dans_intervalle::int), 1), round(100.0 * avg((decision = 'ACCEPTED')::int), 1)
FROM pr;

\pset pager off
SELECT now()::timestamp(0) AS calcule_le;
SELECT indicateur, valeur, unite, cible FROM pilotage.v_kpi_labo;
SELECT * FROM pilotage.v_previa_segments ORDER BY axe, segment;
