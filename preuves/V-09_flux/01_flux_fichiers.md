| Flux | Fichier(s) labo | Zone MinIO | Table PostgreSQL |
|---|---|---|---|
| F-01 SAP | sap_material, sap_supplier, purchase_order_line | raw/source | source.* |
| F-02 SupplierHub | supplierhub_catalog | raw/source | source.supplierhub_catalog |
| F-04 Product Master | product_master | raw/reference (écart : curated attendu) | source.product_master |
| F-05 raw → curated | aucun (transformation dbt) | curated vide | - |
| F-06 → Data Mart | aucun (transformation dbt) | - | dbt_lab.mart_supplier_spend |
Hors périmètre : F-03 siteops (incertain), F-07 previa. legacybuy : question E-07.
