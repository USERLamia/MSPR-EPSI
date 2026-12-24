-- Compte les lignes de chaque table de la base (sert à comparer avant / après restauration).
SELECT table_schema || '.' || table_name AS nom_table,
       (xpath('/row/c/text()',
              query_to_xml(format('SELECT count(*) AS c FROM %I.%I', table_schema, table_name), false, true, '')
       ))[1]::text::bigint AS lignes
FROM information_schema.tables
WHERE table_type = 'BASE TABLE'
  AND table_schema NOT IN ('pg_catalog', 'information_schema')
ORDER BY 1;
