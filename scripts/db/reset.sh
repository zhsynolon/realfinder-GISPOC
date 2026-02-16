#!/usr/bin/env bash
set -euo pipefail

# Resets the local DB (drops docker volume) and re-initializes schema + sample seed.
docker compose down -v
docker compose up -d
