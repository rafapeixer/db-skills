-- Estimated row count and size of every user table, from planner statistics.
-- Read-only and cheap: reads pg_class, never scans the tables.
SELECT n.nspname AS schema,
       c.relname AS table_name,
       c.reltuples::bigint AS estimated_rows,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p')
  AND n.nspname NOT IN ('pg_catalog', 'information_schema')
  AND n.nspname NOT LIKE 'pg_toast%'
ORDER BY c.reltuples DESC
LIMIT 50;
