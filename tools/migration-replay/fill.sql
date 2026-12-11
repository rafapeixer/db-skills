-- Fill every table in schema public with :rows synthetic rows.
-- Values follow the row number g, so primary keys and unique columns stay
-- unique and integer foreign keys point inside 1..:rows. Foreign key and user
-- triggers are skipped during the load (session_replication_role = replica).
-- Identity and generated columns are left to the database.
SET session_replication_role = replica;
SET maintenance_work_mem = '256MB';
SELECT set_config('fill.rows', :'rows', false);
DO $$
DECLARE
  rel record;
  col record;
  cols text;
  vals text;
  expr text;
  n bigint := current_setting('fill.rows')::bigint;
BEGIN
  FOR rel IN
    SELECT c.oid, c.relname FROM pg_class c
    JOIN pg_namespace s ON s.oid = c.relnamespace AND s.nspname = 'public'
    WHERE c.relkind IN ('r', 'p') AND NOT c.relispartition
    ORDER BY c.relname
  LOOP
    cols := ''; vals := '';
    FOR col IN
      SELECT a.attname, a.atttypid, format_type(a.atttypid, a.atttypmod) AS typ,
             t.typtype, t.typcategory
      FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid
      WHERE a.attrelid = rel.oid AND a.attnum > 0 AND NOT a.attisdropped
        AND a.attidentity = '' AND a.attgenerated = ''
      ORDER BY a.attnum
    LOOP
      expr := CASE
        WHEN col.atttypid IN ('int2'::regtype, 'int4'::regtype, 'int8'::regtype, 'numeric'::regtype)
          THEN '(g)'
        WHEN col.atttypid IN ('float4'::regtype, 'float8'::regtype) THEN '(g * 1.5)'
        WHEN col.atttypid = 'bool'::regtype THEN '(g % 2 = 0)'
        WHEN col.atttypid = 'uuid'::regtype THEN 'gen_random_uuid()'
        WHEN col.atttypid = 'date'::regtype THEN '(date ''2026-01-01'' - (g % 3650)::int)'
        WHEN col.atttypid IN ('timestamptz'::regtype, 'timestamp'::regtype)
          THEN '(timestamptz ''2026-01-01'' - make_interval(secs => g))'
        WHEN col.atttypid IN ('json'::regtype, 'jsonb'::regtype) THEN '''{}'''
        WHEN col.atttypid = 'bytea'::regtype THEN 'decode(md5(g::text), ''hex'')'
        WHEN col.typtype = 'e' THEN format('(SELECT min(enumlabel) FROM pg_enum WHERE enumtypid = %s)', col.atttypid)
        WHEN col.typcategory = 'S' THEN coalesce(
          -- A CHECK that lists allowed values (status IN ('new', ...)): use the first one.
          (SELECT quote_literal(substring(pg_get_constraintdef(k.oid) FROM '''([^'']*)'''))
           FROM pg_constraint k
           WHERE k.conrelid = rel.oid AND k.contype = 'c'
             AND pg_get_constraintdef(k.oid) ~ ('\m' || col.attname || '\M')
             AND pg_get_constraintdef(k.oid) ~ ''''
           LIMIT 1),
          '(''v'' || g)')
        ELSE NULL
      END;
      CONTINUE WHEN expr IS NULL;  -- unknown type: leave it to its default or NULL
      cols := cols || CASE WHEN cols = '' THEN '' ELSE ', ' END || quote_ident(col.attname);
      vals := vals || CASE WHEN vals = '' THEN '' ELSE ', ' END || expr || '::' || col.typ;
    END LOOP;
    IF cols <> '' THEN
      EXECUTE format('INSERT INTO %I (%s) OVERRIDING SYSTEM VALUE SELECT %s FROM generate_series(1, %s) AS g',
                     rel.relname, cols, vals, n);
    ELSE
      EXECUTE format('INSERT INTO %I DEFAULT VALUES', rel.relname);
    END IF;
  END LOOP;
END $$;
