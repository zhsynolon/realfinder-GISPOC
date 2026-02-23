# Global Addresses Database (Blueprint)

Building a **global addresses database** is mostly an ETL + normalization problem: every country formats addresses differently, data sources vary in quality, and you need a schema that supports both **geocoding/search** and **traceability** back to the source.

This repo provides a pragmatic reference setup:

- **Database**: PostgreSQL + PostGIS (geospatial) + `pg_trgm` (fuzzy text search)
- **Data sources**: OpenAddresses + OpenStreetMap (optionally add official/postal datasets per country)
- **Pipeline pattern**: ingest raw → normalize/parse → dedupe → index for search

## What you’re trying to support

- **Forward search** (text → best matching address candidates)
- **Reverse lookup** (lat/lon → nearest address)
- **Partial / messy input** (“221B baker st london”, missing postcode, typos)
- **Explainability** (where did this address come from? when was it updated? license?)

## Data sources (practical starting point)

- **OpenAddresses (OA)**: point addresses for many regions, usually as CSV per dataset.
- **OpenStreetMap (OSM)**: address tags on buildings/POIs; coverage varies by country/city.
- **Administrative boundaries**: for consistent `admin1/admin2/locality` (often from OSM; alternatives include Natural Earth for coarse levels).

Important constraints:

- **Licensing**: OA and OSM have different licenses/attribution requirements; keep `source` metadata and document usage.
- **Coverage**: no single dataset is complete globally—expect gaps and mixed precision.

## Canonical schema (what to store)

Use one canonical table for query/search, plus staging tables for each source.

Core columns that work globally:

- **Provenance**: `source`, `source_id`, `dataset_version`, `ingested_at`
- **Address components**: `country_code` (ISO-3166-1 alpha-2), `postcode`, `admin1`, `admin2`, `locality`, `neighbourhood`, `street`, `house_number`, `unit`
- **Display/search**: `label` (formatted), `label_norm` (normalized for search)
- **Geospatial**: `geom` (Point, SRID 4326)

You’ll find an example DDL in `db/schema.sql`.

## Normalization & parsing

For global free-text input, you typically want:

- **Unicode normalization + case folding** (NFKC, lowercase)
- **Diacritics handling** (optionally strip for search while keeping original for display)
- **Tokenization/parsing** into components (street/number/unit/city/postcode)

If you need robust global parsing, the common approach is **libpostal** (trained worldwide); otherwise start with “store structured fields from sources” and only parse user input at query time.

## ETL flow (recommended pattern)

1. **Ingest raw** source rows into a staging table (no transformation except types).
2. **Transform** into canonical columns, build `label` and `label_norm`.
3. **Attach admin areas** (optional): spatial join point → boundary polygons.
4. **Deduplicate**:
   - Exact: (`source`,`source_id`) unique
   - Cross-source: match on \(country_code + postcode + street + house_number + proximity\)
5. **Index** for search and reverse lookup.
6. **Version/update**: store `dataset_version` and timestamps so you can refresh/replace safely.

## Local setup (Postgres + PostGIS)

1. Start the database:

```bash
docker compose up -d
```

2. Create schema:

```bash
psql "postgresql://address:address@localhost:5432/addressdb" -f db/schema.sql
```

## Loading OpenAddresses (example)

OpenAddresses datasets are typically CSV with columns like:
`LON,LAT,NUMBER,STREET,UNIT,CITY,DISTRICT,REGION,POSTCODE,ID,HASH`.

This repo includes a minimal loader in `etl/load_openaddresses.py`:

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r etl/requirements.txt
python etl/load_openaddresses.py --db-url "postgresql://address:address@localhost:5432/addressdb" --country-code US --csv /path/to/openaddresses.csv --dataset-version 2026-02
```

## Query patterns

- **Nearest address to a point**:

```sql
SELECT id, label
FROM address
WHERE country_code = 'US'
ORDER BY geom <-> ST_SetSRID(ST_MakePoint(-73.9855, 40.7580), 4326)
LIMIT 10;
```

- **Fuzzy text search** (typos/partial):

```sql
SELECT id, label
FROM address
WHERE country_code = 'GB'
  AND label_norm % '221b baker st london'
ORDER BY similarity(label_norm, '221b baker st london') DESC
LIMIT 20;
```

## Scaling notes (when it gets big)

- **Partition by country** (or by geohash/region) once tables are huge.
- **Bulk load** with `COPY` into staging, then insert/upsert into canonical.
- **Keep staging** so you can re-run transforms without re-downloading.

## Next steps you’ll likely add

- OSM ingest (planet extracts) + tag extraction (`addr:*`)
- Boundary tables + spatial joins for consistent admin fields
- A search API (e.g. `/search?q=...&lat=...&lon=...`) with ranking