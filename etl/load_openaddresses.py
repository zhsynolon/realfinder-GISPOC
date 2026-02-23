#!/usr/bin/env python3

import argparse
import csv
import hashlib
import io
import os
import sys
from typing import Any

import psycopg
from tqdm import tqdm


def _clean(v: Any) -> str | None:
    if v is None:
        return None
    s = str(v).strip()
    return s if s else None


def _parse_float(v: Any) -> float | None:
    s = _clean(v)
    if s is None:
        return None
    try:
        return float(s)
    except ValueError:
        return None


def _stable_fallback_id(*parts: Any) -> str:
    joined = "\x1f".join("" if p is None else str(p) for p in parts)
    return hashlib.sha1(joined.encode("utf-8")).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description="Load an OpenAddresses CSV into Postgres.")
    ap.add_argument("--db-url", required=True, help="Postgres connection string")
    ap.add_argument("--country-code", required=True, help="ISO-3166-1 alpha-2, e.g. US")
    ap.add_argument("--csv", required=True, help="Path to an OpenAddresses CSV file")
    ap.add_argument("--dataset-version", required=True, help="Your dataset/version label, e.g. 2026-02")
    ap.add_argument("--limit", type=int, default=0, help="Optional row limit (0 = no limit)")
    args = ap.parse_args()

    country_code = args.country_code.strip().upper()
    if len(country_code) != 2:
        raise SystemExit("--country-code must be a 2-letter ISO code (e.g. US, GB, IN)")

    csv_path = args.csv
    if not os.path.exists(csv_path):
        raise SystemExit(f"CSV not found: {csv_path}")

    dataset_version = args.dataset_version.strip()
    if not dataset_version:
        raise SystemExit("--dataset-version cannot be empty")

    row_limit = int(args.limit or 0)
    if row_limit < 0:
        raise SystemExit("--limit must be >= 0")

    with psycopg.connect(args.db_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT to_regclass('public.address') IS NOT NULL AS has_address,
                       to_regclass('public.staging_openaddresses') IS NOT NULL AS has_staging
                """
            )
            has_address, has_staging = cur.fetchone()
            if not has_address or not has_staging:
                raise SystemExit(
                    "Missing tables. Create the schema first:\n"
                    "  psql <db-url> -f db/schema.sql"
                )

            cur.execute(
                """
                CREATE TEMP TABLE tmp_oa_import (
                  source_id    TEXT NOT NULL,
                  lon          DOUBLE PRECISION,
                  lat          DOUBLE PRECISION,
                  house_number TEXT,
                  street       TEXT,
                  unit         TEXT,
                  city         TEXT,
                  district     TEXT,
                  region       TEXT,
                  postcode     TEXT
                ) ON COMMIT DROP
                """
            )

            buf = io.StringIO()
            writer = csv.writer(buf, lineterminator="\n")

            with open(csv_path, newline="", encoding="utf-8") as f:
                reader = csv.DictReader(f)
                if not reader.fieldnames:
                    raise SystemExit("CSV appears to have no header row.")

                with cur.copy(
                    """
                    COPY tmp_oa_import (
                      source_id, lon, lat, house_number, street, unit, city, district, region, postcode
                    )
                    FROM STDIN WITH (FORMAT csv)
                    """
                ) as copy:
                    for i, row in enumerate(tqdm(reader, desc="Reading CSV")):
                        if row_limit and i >= row_limit:
                            break

                        r = {str(k).strip().lower(): v for k, v in row.items()}

                        lon = _parse_float(r.get("lon"))
                        lat = _parse_float(r.get("lat"))
                        house_number = _clean(r.get("number"))
                        street = _clean(r.get("street"))
                        unit = _clean(r.get("unit"))
                        city = _clean(r.get("city"))
                        district = _clean(r.get("district"))
                        region = _clean(r.get("region"))
                        postcode = _clean(r.get("postcode"))

                        source_id = _clean(r.get("hash")) or _clean(r.get("id"))
                        if source_id is None:
                            source_id = _stable_fallback_id(
                                country_code,
                                lon,
                                lat,
                                house_number,
                                street,
                                unit,
                                city,
                                district,
                                region,
                                postcode,
                            )

                        writer.writerow(
                            [
                                source_id,
                                lon,
                                lat,
                                house_number,
                                street,
                                unit,
                                city,
                                district,
                                region,
                                postcode,
                            ]
                        )
                        copy.write(buf.getvalue())
                        buf.seek(0)
                        buf.truncate(0)

            cur.execute(
                """
                INSERT INTO staging_openaddresses (
                  country_code, dataset_version, source_id,
                  lon, lat, house_number, street, unit, city, district, region, postcode
                )
                SELECT
                  %s, %s, source_id,
                  lon, lat, house_number, street, unit, city, district, region, postcode
                FROM tmp_oa_import
                ON CONFLICT (country_code, dataset_version, source_id) DO UPDATE
                SET lon          = EXCLUDED.lon,
                    lat          = EXCLUDED.lat,
                    house_number = EXCLUDED.house_number,
                    street       = EXCLUDED.street,
                    unit         = EXCLUDED.unit,
                    city         = EXCLUDED.city,
                    district     = EXCLUDED.district,
                    region       = EXCLUDED.region,
                    postcode     = EXCLUDED.postcode,
                    ingested_at  = now()
                """,
                (country_code, dataset_version),
            )

            cur.execute(
                r"""
                WITH src AS (
                  SELECT
                    'openaddresses'::text AS source,
                    s.source_id,
                    s.dataset_version,
                    s.country_code,
                    NULLIF(s.postcode, '') AS postcode,
                    NULLIF(s.region, '') AS admin1,
                    NULLIF(s.district, '') AS admin2,
                    NULLIF(s.city, '') AS locality,
                    NULL::text AS neighbourhood,
                    NULLIF(s.street, '') AS street,
                    NULLIF(s.house_number, '') AS house_number,
                    NULLIF(s.unit, '') AS unit,
                    concat_ws(', ',
                      NULLIF(btrim(concat_ws(' ',
                        NULLIF(s.house_number, ''),
                        NULLIF(s.street, ''),
                        NULLIF(s.unit, '')
                      )), ''),
                      NULLIF(s.city, ''),
                      NULLIF(s.district, ''),
                      NULLIF(s.region, ''),
                      NULLIF(s.postcode, ''),
                      s.country_code
                    ) AS label,
                    CASE
                      WHEN s.lon IS NOT NULL AND s.lat IS NOT NULL
                      THEN ST_SetSRID(ST_MakePoint(s.lon, s.lat), 4326)
                      ELSE NULL
                    END AS geom
                  FROM staging_openaddresses s
                  WHERE s.country_code = %s AND s.dataset_version = %s
                )
                INSERT INTO address (
                  source, source_id, dataset_version, country_code, postcode,
                  admin1, admin2, locality, neighbourhood,
                  street, house_number, unit,
                  label, label_norm, geom
                )
                SELECT
                  source,
                  source_id,
                  dataset_version,
                  country_code,
                  postcode,
                  admin1,
                  admin2,
                  locality,
                  neighbourhood,
                  street,
                  house_number,
                  unit,
                  label,
                  lower(regexp_replace(label, '\s+', ' ', 'g')) AS label_norm,
                  geom
                FROM src
                ON CONFLICT (source, source_id) DO UPDATE
                SET dataset_version = EXCLUDED.dataset_version,
                    ingested_at     = now(),
                    country_code    = EXCLUDED.country_code,
                    postcode        = EXCLUDED.postcode,
                    admin1          = EXCLUDED.admin1,
                    admin2          = EXCLUDED.admin2,
                    locality        = EXCLUDED.locality,
                    neighbourhood   = EXCLUDED.neighbourhood,
                    street          = EXCLUDED.street,
                    house_number    = EXCLUDED.house_number,
                    unit            = EXCLUDED.unit,
                    label           = EXCLUDED.label,
                    label_norm      = EXCLUDED.label_norm,
                    geom            = EXCLUDED.geom
                """,
                (country_code, dataset_version),
            )

        conn.commit()

    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BrokenPipeError:
        # Allows piping output without stack traces (e.g. head)
        sys.exit(0)

