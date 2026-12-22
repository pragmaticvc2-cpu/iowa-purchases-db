-- S1. Самые тяжёлые запросы проекта по суммарному времени
SELECT calls, round(total_exec_time::numeric,2) AS total_ms,
       round(mean_exec_time::numeric,2) AS mean_ms, rows,
       left(regexp_replace(query, '[[:space:]]+', ' ', 'g'),180) AS statement
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND query ILIKE '%iowa.%' AND query NOT ILIKE '%pg_stat_statements%'
ORDER BY total_exec_time DESC LIMIT 8;

-- S2. Наиболее частые запросы
SELECT calls, round(mean_exec_time::numeric,2) AS mean_ms,
       left(regexp_replace(query, '[[:space:]]+', ' ', 'g'),180) AS statement
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND query ILIKE '%iowa.%' AND query NOT ILIKE '%pg_stat_statements%'
ORDER BY calls DESC, total_exec_time DESC LIMIT 8;

-- S3. Использование и размер индексов основной таблицы
SELECT indexrelname, idx_scan, idx_tup_read, pg_relation_size(indexrelid) AS bytes
FROM pg_stat_user_indexes WHERE schemaname='iowa' AND relname='purchase_line'
ORDER BY indexrelname;

-- S4. Таблицы, их индексы и общий объём на диске
SELECT relname, pg_table_size(relid) AS table_bytes, pg_indexes_size(relid) AS index_bytes,
       pg_total_relation_size(relid) AS total_bytes
FROM pg_stat_user_tables WHERE schemaname='iowa'
ORDER BY total_bytes DESC;
