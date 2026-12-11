"""Load the raw Inside Airbnb CSV files into the bronze schema.

Every column is stored as text on purpose: bronze keeps the data exactly
as it arrived, and all typing and cleaning happens in silver.

Run from the project root:
    python src/load_bronze.py
"""

import os
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
from dotenv import load_dotenv
from sqlalchemy import create_engine, text

PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = PROJECT_ROOT / "data" / "raw"

# (source file, bronze table)
SOURCES = [
    ("listings_detailed.csv", "listings"),
    ("reviews_summary.csv", "reviews"),
    ("neighbourhoods.csv", "neighbourhoods"),
]


def get_engine():
    load_dotenv(PROJECT_ROOT / ".env")
    url = os.getenv("DATABASE_URL")
    if not url:
        raise SystemExit("DATABASE_URL is not set. Copy .env.example to .env and fill it in.")
    return create_engine(url)


def load_file(engine, file_name, table):
    path = RAW_DIR / file_name

    # dtype=str keeps everything as text. Only truly empty fields become NULL;
    # strings pandas would treat as missing by default, such as "None" (every
    # value of host_verifications), are kept exactly as they appear in the file.
    df = pd.read_csv(path, dtype=str, keep_default_na=False, na_values=[""])

    df["_source_file"] = file_name
    df["_loaded_at"] = datetime.now(timezone.utc)

    df.to_sql(table, engine, schema="bronze", if_exists="replace", index=False, chunksize=10_000)

    with engine.connect() as conn:
        count = conn.execute(text(f"SELECT count(*) FROM bronze.{table}")).scalar()
    print(f"bronze.{table:<15} {count:>8,} rows  <- {file_name}")


def main():
    engine = get_engine()
    for file_name, table in SOURCES:
        load_file(engine, file_name, table)


if __name__ == "__main__":
    main()
