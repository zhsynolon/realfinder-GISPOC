#!/usr/bin/env bash
set -euo pipefail

# Re-apply sample seed into an existing DB (idempotent).
POSTGRES_DB="${POSTGRES_DB:-realfinder}"
POSTGRES_USER="${POSTGRES_USER:-realfinder}"

docker compose exec -T db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" < db/seed/001_dubai_sample.sql
