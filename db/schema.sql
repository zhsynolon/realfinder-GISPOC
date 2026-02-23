BEGIN;

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Canonical address table for search + reverse lookup.
CREATE TABLE IF NOT EXISTS address (
  id             BIGSERIAL PRIMARY KEY,
  source         TEXT NOT NULL,
  source_id      TEXT NOT NULL,
  dataset_version TEXT NOT NULL,
  ingested_at    TIMESTAMPTZ NOT NULL DEFAULT now(),

  country_code   CHAR(2) NOT NULL CHECK (char_length(country_code) = 2),
  postcode       TEXT,

  admin1         TEXT,
  admin2         TEXT,
  locality       TEXT,
  neighbourhood  TEXT,

  street         TEXT,
  house_number   TEXT,
  unit           TEXT,

  label          TEXT NOT NULL,
  label_norm     TEXT NOT NULL,

  geom           geometry(Point, 4326)
);

CREATE UNIQUE INDEX IF NOT EXISTS address_source_uidx
  ON address (source, source_id);

CREATE INDEX IF NOT EXISTS address_geom_gix
  ON address USING GIST (geom);

CREATE INDEX IF NOT EXISTS address_country_postcode_idx
  ON address (country_code, postcode);

CREATE INDEX IF NOT EXISTS address_label_norm_trgm_gin
  ON address USING GIN (label_norm gin_trgm_ops);

-- Minimal staging table for OpenAddresses.
CREATE TABLE IF NOT EXISTS staging_openaddresses (
  country_code    CHAR(2) NOT NULL CHECK (char_length(country_code) = 2),
  dataset_version TEXT NOT NULL,
  source_id       TEXT NOT NULL,
  ingested_at     TIMESTAMPTZ NOT NULL DEFAULT now(),

  lon             DOUBLE PRECISION,
  lat             DOUBLE PRECISION,
  house_number    TEXT,
  street          TEXT,
  unit            TEXT,
  city            TEXT,
  district        TEXT,
  region          TEXT,
  postcode        TEXT,

  PRIMARY KEY (country_code, dataset_version, source_id)
);

COMMIT;
