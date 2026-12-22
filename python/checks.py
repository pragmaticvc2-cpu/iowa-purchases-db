"""Сверка с CSV и воспроизводимые проверки прав, ограничений и отката."""
from collections import Counter
from decimal import Decimal
import zipfile

import pandas as pd
from psycopg import errors

from common import DATA, SOURCE, queries, save_json


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def demo_transaction(db):
    line = "INV-65833400018"
    original = db.execute("SELECT amount_usd FROM iowa.purchase_line WHERE line_id=%s", (line,)).fetchone()
    journal = db.execute("SELECT count(*) AS n FROM iowa.audit_log WHERE line_id=%s", (line,)).fetchone()
    try:
        with db.transaction():
            db.execute("SET LOCAL ROLE iowa_operator")
            db.execute("UPDATE iowa.purchase_line SET amount_usd=amount_usd+0.01 WHERE line_id=%s", (line,))
            db.execute("RESET ROLE")
            event = db.execute("""SELECT acting_role, new_row->>'amount_usd' AS new_amount
                                  FROM iowa.audit_log WHERE line_id=%s ORDER BY event_id DESC LIMIT 1""",
                               (line,)).fetchone()
            require(event["acting_role"] == "iowa_operator" and
                    Decimal(event["new_amount"]) == original["amount_usd"] + Decimal("0.01"), "Ошибка аудита")
            db.execute("SET LOCAL ROLE iowa_operator")
            db.execute("UPDATE iowa.purchase_line SET ordered_on=DATE '2023-12-31' WHERE line_id=%s", (line,))
            raise AssertionError("Триггер пропустил дату вне периода")
    except errors.CheckViolation as exc:
        require("вне периода" in exc.diag.message_primary, "Сработало другое ограничение")
        message = exc.diag.message_primary
    restored = db.execute("SELECT amount_usd FROM iowa.purchase_line WHERE line_id=%s", (line,)).fetchone()
    after = db.execute("SELECT count(*) AS n FROM iowa.audit_log WHERE line_id=%s", (line,)).fetchone()
    require(restored == original and after == journal, "Неполный откат")
    return {"ошибка": message, "SQLSTATE": "23514", "сумма после отката": restored["amount_usd"],
            "аудит": "поправка оператора и запись журнала откатились вместе"}


def test_rights(db):
    cases = [
        ("iowa_analyst", "SELECT * FROM iowa.mv_store_month LIMIT 1", True),
        ("iowa_analyst", "SELECT iowa.store_net('2191',date '2024-01-01')", True),
        ("iowa_analyst", "SELECT * FROM iowa.purchase_line LIMIT 1", False),
        ("iowa_operator", "SELECT * FROM iowa.v_operation LIMIT 1", True),
        ("iowa_operator", "SELECT * FROM iowa.audit_log LIMIT 1", False),
        ("iowa_auditor", "SELECT * FROM iowa.audit_log LIMIT 1", True),
        ("iowa_auditor", "DELETE FROM iowa.purchase_line WHERE false", False),
        ("iowa_admin", "UPDATE iowa.purchase_line SET liters=liters WHERE false", True),
        ("iowa_admin", "DELETE FROM iowa.audit_log WHERE false", False),
        ("iowa_admin", "UPDATE iowa.import_batch SET last_day=last_day WHERE false", False),
    ]
    tested = []
    for role, statement, expected in cases:
        try:
            with db.transaction(force_rollback=True):
                db.execute("SET LOCAL ROLE " + role)  # роль из фиксированного списка выше
                db.execute(statement)
            allowed = True
        except errors.InsufficientPrivilege:
            allowed = False
        require(allowed == expected, f"Неверные права {role}: {statement}")
        tested.append({"role": role, "query": statement, "allowed": allowed})
    return tested


def test_audit(db):
    # Демонстрационная строка и её история существуют только внутри откатываемой транзакции.
    with db.transaction(force_rollback=True):
        db.execute("SET LOCAL ROLE iowa_admin")
        db.execute("""INSERT INTO iowa.purchase_line
                      SELECT 'DEMO-AUDIT', ordered_on,batch_id,site_id,product_id,bottles,amount_usd,liters
                      FROM iowa.purchase_line WHERE line_id='INV-65833400018'""")
        db.execute("UPDATE iowa.purchase_line SET amount_usd=amount_usd+1 WHERE line_id='DEMO-AUDIT'")
        db.execute("DELETE FROM iowa.purchase_line WHERE line_id='DEMO-AUDIT'")
        events = db.execute("""SELECT operation, old_row IS NOT NULL AS old_present,
                               new_row IS NOT NULL AS new_present FROM iowa.audit_log
                               WHERE line_id='DEMO-AUDIT' ORDER BY event_id""").fetchall()
        require([(r["operation"],r["old_present"],r["new_present"]) for r in events] ==
                [("INSERT",False,True),("UPDATE",True,True),("DELETE",True,False)], "Неполная история")
    return events


def test_refresh(db):
    with db.transaction(force_rollback=True):
        db.execute("SET LOCAL ROLE iowa_admin")
        query = "SELECT iowa.store_net('2191', date '2024-01-01') AS net"
        original = db.execute(query).fetchone()["net"]
        db.execute("""UPDATE iowa.purchase_line SET amount_usd=amount_usd+1
                      WHERE line_id='INV-65833400018'""")
        cached = db.execute(query).fetchone()["net"]
        db.execute("REFRESH MATERIALIZED VIEW iowa.mv_store_month")
        refreshed = db.execute(query).fetchone()["net"]
        require(cached == original and refreshed == original + 1, "Ошибка обновления витрины")
    require(db.execute(query).fetchone()["net"] == original, "Витрина изменилась после отката")
    return {"before": original, "after_edit": cached, "after_refresh": refreshed, "after_rollback": original}


def reconcile(db):
    expected = []
    metrics = Counter()
    cols = ["invoice_id","ordered_on","store_no","sales_bottles","sales_dollars",
            "state_bottle_cost","state_bottle_retail","store_address"]
    with zipfile.ZipFile(DATA/"iowa-2024.zip") as archive:
        for part in SOURCE["parts"]:
            with archive.open(part["name"]) as file:
                chunks = pd.read_csv(file, usecols=cols, dtype={"store_no": str, "sales_dollars": str},
                                     chunksize=75_000, keep_default_na=False)
                for frame in chunks:
                    amounts = frame["sales_dollars"].map(Decimal)
                    negative = frame["sales_bottles"] < 0
                    metrics["source_rows"] += len(frame)
                    metrics["negative_lines"] += int(negative.sum())
                    metrics["zero_bottles"] += int((frame["sales_bottles"] == 0).sum())
                    metrics["identifier_sign_differences"] += int((frame["invoice_id"].str.startswith("RINV") != negative).sum())
                    for col in ("state_bottle_cost","state_bottle_retail","store_address"):
                        metrics["missing_" + col] += int((frame[col] == "").sum())
                    frame["month"] = frame["ordered_on"].str[:7]
                    frame["purchases_usd"] = amounts.where(~negative, Decimal(0))
                    frame["returns_usd"] = (-amounts).where(negative, Decimal(0))
                    expected.append(frame.groupby(["store_no","month"]).agg(
                        lines=("invoice_id","size"), purchases_usd=("purchases_usd","sum"),
                        returns_usd=("returns_usd","sum"),
                    ))
    source = pd.concat(expected).groupby(level=[0,1]).sum().sort_index()
    source["net_usd"] = source["purchases_usd"] - source["returns_usd"]
    rows = db.execute("""SELECT store_no, to_char(month,'YYYY-MM') AS month, lines,
                                purchases_usd, returns_usd, net_usd FROM iowa.mv_store_month""").fetchall()
    mart = pd.DataFrame(rows).set_index(["store_no","month"]).sort_index()
    pd.testing.assert_frame_equal(source, mart, check_dtype=False, check_index_type=False, check_exact=True)
    metrics["matched_store_months"] = len(mart)
    return dict(metrics)


def run_checks(db):
    print("Сверка всех магазинов и месяцев с пятью исходными CSV…", flush=True)
    report = {"source": reconcile(db)}
    counts = db.execute("""SELECT count(*) AS rows, count(*)-count(DISTINCT line_id) AS duplicates,
                           min(ordered_on) AS first_day, max(ordered_on) AS last_day,
                           sum(amount_usd) AS net_usd, count(*) FILTER (WHERE bottles<0) AS negative_lines
                           FROM iowa.purchase_line""").fetchone()
    require(counts["rows"] == SOURCE["rows"] and counts["duplicates"] == 0 and
            counts["negative_lines"] == report["source"]["negative_lines"], "Неверное число позиций")
    report["database"] = counts
    report["tables"] = {}
    for table in ("county","town","store","store_site","category","vendor","product","purchase_line","import_batch","audit_log"):
        report["tables"][table] = db.execute(f"SELECT count(*) AS n FROM iowa.{table}").fetchone()["n"]
    report["transactions"] = demo_transaction(db)
    report["rights"] = test_rights(db)
    report["audit_events"] = test_audit(db)
    report["refresh"] = test_refresh(db)
    from install import install
    require(not install(db), "Повторный импорт должен пропустить тот же снимок")
    report["repeat_import"] = "тот же снимок пропущен"
    report["queries"] = {}
    for number, (title, sql) in queries().items():
        result = db.execute(sql).fetchall()
        require(bool(result), f"Пустой пример {number}")
        report["queries"][number] = {"title": title, "rows": len(result), "first": result[:5]}
    actual = db.execute("SELECT iowa.store_net('2191','2024-01-12') AS net").fetchone()["net"]
    jan = db.execute("SELECT * FROM iowa.mv_store_month WHERE store_no='2191' AND month='2024-01-01'").fetchone()
    require(actual == jan["net_usd"], "store_net расходится с витриной")
    require(db.execute("SELECT iowa.store_net('NOT-A-STORE','2024-01-12') IS NULL AS ok").fetchone()["ok"],
            "Неизвестный магазин")
    report["example_january"] = jan
    report["server"] = db.execute("SHOW server_version").fetchone()["server_version"]
    save_json("checks.json", report)
    print(f"Пройдено. {counts['rows']:,} позиций, {report['source']['matched_store_months']:,} сверенных итогов.")
