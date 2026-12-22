"""Команды для запуска учебной базы и показа на защите."""
import argparse
import sys
from pathlib import Path

from common import DATA, OUT, connect, queries
from install import install


def show(rows):
    for row in rows:
        print("  " + " | ".join(f"{key} = {value}" for key, value in row.items()))


def money(value):
    return f"{value:,.2f}".replace(",", " ").replace(".", ",") + " USD"


def demo(db):
    print("\n1. Две настоящие позиции из реестра Айовы")
    for key in ("INV-65833400018", "RINV-05063800076"):
        row = db.execute("SELECT * FROM iowa.v_operation WHERE line_id=%s", (key,)).fetchone()
        print(f"  {row['ordered_on']}  {key}  {row['kind']}\n"
              f"  {row['recorded_name']} / {row['label']}: {row['bottles']} бут., {money(row['amount_usd'])}")
    print("\n2. Магазин KEOKUK SPIRITS (2191), январь")
    jan = db.execute("SELECT * FROM iowa.mv_store_month WHERE store_no=%s AND month=%s",
                     ("2191", "2024-01-01")).fetchone()
    print(f"  Позиций: {jan['lines']}. Закупки: {money(jan['purchases_usd'])}. "
          f"Возвраты: {money(jan['returns_usd'])}.\n  Чистые закупки: {money(jan['net_usd'])}.")
    print("\n3. Пять крупнейших магазинов за 2024 год по чистой сумме закупок")
    for rank, row in enumerate(db.execute(queries()["Q1"][1]), start=1):
        print(f"  {rank}. {row['latest_name']} ({row['store_no']}) — {money(row['net_usd'])}")
    from checks import demo_transaction
    print("\n4. Проверка даты, аудита и отката.")
    show([demo_transaction(db)])
    print("\nПодробный сценарий защиты: docs/defense.md")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action")
    setup = sub.add_parser("install", help="установка или проверка версии")
    setup.add_argument("--archive", type=Path, default=DATA/"iowa-2024.zip")
    for action in ("demo", "check", "benchmark", "stats", "export"):
        sub.add_parser(action)
    find = sub.add_parser("line")
    find.add_argument("id", help="номер позиции накладной")
    query = sub.add_parser("query")
    query.add_argument("number", choices=list(queries()))
    args = parser.parse_args()
    action = args.action or "demo"
    with connect() as db:
        if action in ("install", "demo"):
            changed = install(db, getattr(args, "archive", DATA/"iowa-2024.zip"))
            if not changed and action == "install":
                print("Этот снимок уже загружен.")
        if action == "demo":
            demo(db)
        elif action == "line":
            show(db.execute("SELECT * FROM iowa.v_operation WHERE line_id=%s", (args.id,)))
        elif action == "query":
            title, sql = queries()[args.number]
            print(title)
            show(db.execute(sql))
        elif action == "export":
            import pandas as pd
            OUT.mkdir(exist_ok=True)
            data = list(db.execute("SELECT * FROM iowa.mv_store_month ORDER BY store_no, month"))
            pd.DataFrame(data).to_csv(OUT/"store_month.csv", index=False, encoding="utf-8-sig")
            print(f"{len(data)} строк → {OUT / 'store_month.csv'}")
        elif action == "check":
            from checks import run_checks
            run_checks(db)
        elif action in ("benchmark", "stats"):
            from benchmark import measure, statistics
            (measure if action == "benchmark" else statistics)(db)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
