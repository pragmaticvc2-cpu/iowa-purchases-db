from __future__ import annotations

import json
import os
import re
from pathlib import Path

import psycopg
from psycopg.rows import dict_row

ROOT = Path(__file__).resolve().parents[1]
SQL = ROOT / "sql"
DATA = ROOT / "data"
OUT = ROOT / "local-output"
SOURCE = json.loads((DATA / "source.json").read_text(encoding="utf-8"))


def connect():
    return psycopg.connect(
        os.environ.get("IOWA_DSN", ""), autocommit=True, row_factory=dict_row,
        application_name="iowa_purchases", prepare_threshold=None,
    )


def script(db, name):
    db.execute((SQL / name).read_text(encoding="utf-8"))


def queries():
    text = (SQL / "queries.sql").read_text(encoding="utf-8")
    parts = re.split(r"^-- (Q[1-8])\. (.+)$", text, flags=re.MULTILINE)
    return {key: (title, body.strip()) for key, title, body in zip(parts[1::3], parts[2::3], parts[3::3])}


def save_json(name, data):
    OUT.mkdir(exist_ok=True)
    (OUT / name).write_text(json.dumps(data, ensure_ascii=False, indent=2, default=str) + "\n", encoding="utf-8")
