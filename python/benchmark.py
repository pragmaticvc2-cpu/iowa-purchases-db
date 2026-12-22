"""Пять пар планов на одной учебной БД. Постоянные индексы восстанавливаются откатом."""
import re

from common import SQL, queries, save_json, script


def statistics(db):
    db.execute("CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA public")
    parts = re.split(r"^-- S\d+\. (.+)$", (SQL/"statistics.sql").read_text(encoding="utf-8"), flags=re.M)
    data = {title: db.execute(stmt.strip()).fetchall() for title, stmt in zip(parts[1::2], parts[2::2])}
    save_json("statistics.json", data)
    print("Статистика сохранена в local-output/statistics.json")


# Только отношения схемы iowa текущей БД. Общие каталоги и другие БД не входят в отбор.
BUFFERS = """SELECT b.bufferid FROM public.pg_buffercache b
             JOIN pg_class c ON pg_relation_filenode(c.oid)=b.relfilenode
             WHERE b.reldatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
               AND c.relnamespace='iowa'::regnamespace
               AND c.relkind IN ('r','i','m')"""


def clear_buffers(db):
    count = 0
    for _ in range(3):
        result = db.execute(f"""WITH targets AS MATERIALIZED ({BUFFERS})
                                SELECT count(*) FILTER (WHERE public.pg_buffercache_evict(bufferid)) AS n
                                FROM targets""").fetchone()
        count += result["n"]
        left = db.execute(f"SELECT count(*) AS n FROM ({BUFFERS}) b").fetchone()["n"]
        if not left:
            return count
    raise RuntimeError("Буферы схемы заняты. Повторите замер на простаивающей учебной БД.")


def scans(plan):
    names = []
    if "Scan" in plan["Node Type"]:
        names.append(plan["Node Type"] + " " + plan.get("Index Name", plan.get("Relation Name", "")))
    for child in plan.get("Plans", []):
        names.extend(scans(child))
    return names


def measure(db):
    db.execute("CREATE EXTENSION IF NOT EXISTS pg_buffercache WITH SCHEMA public")
    db.execute("VACUUM (ANALYZE) iowa.purchase_line")
    cases = queries()
    report = {"server": db.execute("SHOW server_version").fetchone()["server_version"], "queries": {}}
    expected = {}
    # DDL в PostgreSQL транзакционный. Даже при исключении исходные четыре индекса останутся.
    with db.transaction(force_rollback=True):
        db.execute("SET LOCAL lock_timeout='10s'")
        db.execute("SELECT pg_advisory_xact_lock(1261,2024)")
        for name in ("ix_line_site_day","ix_line_day","ix_line_product_day","ix_line_returns"):
            db.execute("DROP INDEX iowa." + name)
        for phase in ("before", "after"):
            if phase == "after":
                script(db, "indexes.sql")
            for key in ("Q3","Q4","Q5","Q6","Q7"):
                title, statement = cases[key]
                evicted = clear_buffers(db)
                plan = db.execute("EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON) " + statement).fetchone()["QUERY PLAN"][0]
                root = plan["Plan"]
                rows = db.execute(statement).fetchall()
                if phase == "before":
                    expected[key] = rows
                elif rows != expected[key]:
                    raise AssertionError(f"Изменились результаты {key}")
                report["queries"].setdefault(key, {"title":title})[phase] = {
                    "ms":plan["Execution Time"], "shared_read":root["Shared Read Blocks"],
                    "shared_hit":root["Shared Hit Blocks"], "evicted":evicted, "remaining_before_query":0,
                    "scans":scans(root), "rows":len(rows),
                }
                save_json(f"{key}-{phase}.json", plan)
                print(f"{key} {phase}: {plan['Execution Time']:.2f} мс", flush=True)
    save_json("benchmark.json", report)
