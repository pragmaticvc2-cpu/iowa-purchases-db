"""Единая транзакция: проверенный ZIP → временная таблица → схема и витрина."""
import hashlib
import zipfile

from common import DATA, SOURCE, script


def copy_parts(db, archive):
    with zipfile.ZipFile(archive) as source, db.cursor() as cur:
        if sorted(source.namelist()) != sorted(p["name"] for p in SOURCE["parts"]):
            raise ValueError("Состав архива отличается от манифеста")
        for part in SOURCE["parts"]:
            digest = hashlib.sha256()
            with source.open(part["name"]) as file:
                with cur.copy("COPY incoming FROM STDIN (FORMAT CSV, HEADER MATCH, ENCODING 'UTF8')") as stream:
                    for block in iter(lambda: file.read(1024 * 1024), b""):
                        digest.update(block)
                        stream.write(block)
            if digest.hexdigest() != part["sha256"] or cur.rowcount != part["rows"]:
                raise ValueError(f"Контроль содержимого не пройден для {part['name']}")
            print(f"  {part['name']}: {cur.rowcount:,} строк", flush=True)


def install(db, archive=DATA / "iowa-2024.zip"):
    if db.info.server_version < 170000:
        raise ValueError("Нужен PostgreSQL 17 или новее")
    # Ключ зависит от содержимого пяти CSV, а не от настроек упаковщика ZIP.
    key = hashlib.sha256("".join(p["sha256"] for p in SOURCE["parts"]).encode("ascii")).hexdigest()
    with db.transaction():
        db.execute("SELECT pg_advisory_xact_lock(1261, 2024)")
        exists = db.execute("SELECT to_regnamespace('iowa') AS ns").fetchone()["ns"]
        if exists:
            row = db.execute("SELECT snapshot_key, source_rows FROM iowa.import_batch").fetchone()
            if row and row["snapshot_key"] == key and row["source_rows"] == SOURCE["rows"]:
                return False
            raise ValueError("В этой базе другая версия данных. Выберите новую пустую БД.")
        print("Подготовка схемы и загрузка пяти частей CSV…", flush=True)
        script(db, "schema.sql")
        script(db, "stage.sql")
        db.execute("SET LOCAL work_mem='48MB'")
        copy_parts(db, archive)
        db.execute("""INSERT INTO iowa.import_batch (snapshot_key, first_day, last_day, source_rows)
                      VALUES (%s, %s, %s, %s)""",
                   (key, SOURCE["first_day"], SOURCE["last_day"], SOURCE["rows"]))
        print("Построение справочников и связей…", flush=True)
        script(db, "normalize.sql")
        actual = db.execute("SELECT count(*) AS n FROM iowa.purchase_line").fetchone()["n"]
        if actual != SOURCE["rows"]:
            raise ValueError(f"Потеря или размножение позиций: {actual} вместо {SOURCE['rows']}")
        for name in ("views.sql", "triggers_functions.sql", "roles.sql", "indexes.sql"):
            script(db, name)
        db.execute("ANALYZE iowa.purchase_line")
    print(f"Готово. Загружено {actual:,} позиций.", flush=True)
    return True
