# realfinder-GISPOC

## Local database (addresses + properties)

This repo includes a minimal Postgres/PostGIS schema to support URL-driven address browsing like:

- `/uae/dubai/jlt` (show properties in all buildings under JLT)
- `/uae/dubai/jlt/jbc1` (show properties in JBC1)

### Quick start

1. Copy env file:

```bash
cp .env.example .env
```

2. Start DB:

```bash
docker compose up -d
```

On first start, Docker will initialize:
- extensions: `postgis`, `ltree`
- schema: `address_nodes`, `properties`
- sample seed data for Dubai/JLT/JBC1

### Example queries

```bash
docker compose exec db psql -U realfinder -d realfinder
```

```sql
-- Resolve a URL path -> node:
SELECT id, name, path::text, ('/' || replace(path::text, '.', '/')) AS url
FROM address_nodes
WHERE path = 'uae.dubai.jlt.jbc1'::ltree;

-- All properties under /uae/dubai/jlt (includes descendants):
SELECT id, name, unit_number, full_address
FROM get_properties_for_node('uae.dubai.jlt'::ltree)
ORDER BY id;
```

### Docs

See `docs/address-data-sources.md` for realistic options to source address data globally and how to derive parent/child relationships from OSM.