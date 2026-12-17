"""Postgres access. Everything goes through the named functions in the `brain` schema."""

import datetime
import decimal
import json
import os

import psycopg
from psycopg.rows import dict_row


def connect(read_only: bool = False) -> psycopg.Connection:
    # prepare_threshold=None: no server-side prepared statements, so it also works through
    # Supabase's pooler in transaction mode.
    conn = psycopg.connect(os.environ["DATABASE_URL"], row_factory=dict_row, prepare_threshold=None)
    if read_only:
        conn.read_only = True
    return conn


def plain(value):
    """Make a database value JSON-friendly."""
    if isinstance(value, (datetime.date, datetime.datetime)):
        return value.isoformat()
    if isinstance(value, decimal.Decimal):
        return float(value)
    if isinstance(value, list):
        return [plain(v) for v in value]
    if isinstance(value, dict):
        return {k: plain(v) for k, v in value.items()}
    return value


def rows(sql: str, params: tuple = (), read_only: bool = True) -> list[dict]:
    with connect(read_only=read_only) as conn:
        result = conn.execute(sql, params).fetchall()
    return [plain(dict(r)) for r in result]


def scalar(sql: str, params: tuple = (), read_only: bool = True):
    with connect(read_only=read_only) as conn:
        row = conn.execute(sql, params).fetchone()
    return plain(next(iter(row.values()))) if row else None


def ingest_meeting(payload: dict) -> dict:
    return scalar("select brain.ingest_meeting(%s::jsonb)", (json.dumps(payload),), read_only=False)


def set_meeting_review(meeting_id: int, status: str) -> str:
    return scalar("select brain.set_meeting_review(%s, %s)", (meeting_id, status), read_only=False)


def ingested_doc_ids() -> set[str]:
    return {r["source_doc_id"] for r in rows(
        "select source_doc_id from brain.meetings where source_doc_id is not null")}


def drift_report() -> dict:
    return scalar("select brain.drift_report()")


def meeting_review(meeting_id: int) -> dict | None:
    return scalar("select brain.meeting_review(%s)", (meeting_id,))


def correct_meeting(meeting_id: int, changes: list[dict], note: str, user_id: str) -> dict:
    return scalar("select brain.correct_meeting(%s, %s::jsonb, %s, %s)",
                  (meeting_id, json.dumps(changes), note, user_id), read_only=False)
