"""Load every file in raw/ into the `raw` schema, unchanged.

Design choices:
- Idempotent: the raw schema is dropped and recreated on every run, so running
  this twice gives the same result.
- No cleaning here. CSV columns are loaded as text; each JSONL line is loaded
  as one jsonb value. All typing, renaming and fixing happens in dbt staging
  models, where every fix is visible and tested. Loading as text also means a
  badly formatted value can never make a row disappear at load time.
- JSONL files keep their file name and line number, so any row can be traced
  back to the exact line it came from.
"""

import csv
import json
import os
from pathlib import Path

import psycopg

RAW_DIR = Path(__file__).resolve().parent.parent / "raw"

# raw file -> table name in the raw schema
CSV_FILES = {
    "workspaces.csv": "workspaces",
    "workspace_plan_history.csv": "workspace_plan_history",
    "users.csv": "users",
    "plans.csv": "plans",
    "provider_quotas.csv": "provider_quotas",
    "enrich_runs.csv": "enrich_runs",
    "credit_ledger.csv": "credit_ledger",
    "product_events.csv": "product_events",
    "marketing/signup_attribution.csv": "signup_attribution",
    "marketing/ad_spend.csv": "ad_spend",
    "billing/subscriptions.csv": "subscriptions",
    "billing/invoices.csv": "invoices",
    "people/crm_contacts.csv": "crm_contacts",
    "people/scraped_profiles.csv": "scraped_profiles",
}

# table name -> glob of JSONL files that feed it
JSONL_FILES = {
    "provider_calls": "provider_calls/*.jsonl",
    "vendor_people": "people/vendor_people.jsonl",
}


def quote_ident(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def load_csv(cur, path: Path, table: str) -> int:
    with path.open(newline="", encoding="utf-8") as f:
        header = next(csv.reader(f))
    columns = ", ".join(f"{quote_ident(c)} text" for c in header)
    cur.execute(f"create table raw.{table} ({columns})")
    with path.open("rb") as f, cur.copy(
        f"copy raw.{table} from stdin with (format csv, header true)"
    ) as copy:
        while chunk := f.read(1 << 20):
            copy.write(chunk)
    cur.execute(f"select count(*) from raw.{table}")
    return cur.fetchone()[0]


def load_jsonl(cur, pattern: str, table: str) -> int:
    cur.execute(
        f"create table raw.{table} (_file text, _line int, payload jsonb)"
    )
    with cur.copy(f"copy raw.{table} (_file, _line, payload) from stdin") as copy:
        for path in sorted(RAW_DIR.glob(pattern)):
            rel = str(path.relative_to(RAW_DIR))
            with path.open(encoding="utf-8") as f:
                for line_no, line in enumerate(f, start=1):
                    if not line.strip():
                        continue
                    json.loads(line)  # fail loudly on invalid JSON
                    copy.write_row((rel, line_no, line.strip()))
    cur.execute(f"select count(*) from raw.{table}")
    return cur.fetchone()[0]


def main() -> None:
    with psycopg.connect(autocommit=False) as conn, conn.cursor() as cur:
        cur.execute("drop schema if exists raw cascade")
        cur.execute("create schema raw")
        for file_name, table in CSV_FILES.items():
            n = load_csv(cur, RAW_DIR / file_name, table)
            print(f"raw.{table:<24} {n:>8} rows  <- {file_name}")
        for table, pattern in JSONL_FILES.items():
            n = load_jsonl(cur, pattern, table)
            print(f"raw.{table:<24} {n:>8} rows  <- {pattern}")
        conn.commit()


if __name__ == "__main__":
    main()
