-- Address model schema (POC)
-- - address_nodes: hierarchical nodes used to build URLs (country -> city -> area -> building ...)
-- - properties: individual units/listings shown under a node URL

BEGIN;

CREATE TABLE IF NOT EXISTS address_nodes (
  id            BIGSERIAL PRIMARY KEY,
  country_code  TEXT NOT NULL, -- ISO-3166-1 alpha-2 (e.g. 'ae')
  parent_id     BIGINT REFERENCES address_nodes(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  slug          TEXT NOT NULL, -- url-safe (e.g. 'dubai', 'jlt', 'jbc1')
  level         SMALLINT NOT NULL, -- 0 country, 1 city, 2 area, 3 building, ...
  path          LTREE NOT NULL, -- materialized path: 'uae.dubai.jlt.jbc1'
  node_kind     TEXT NOT NULL, -- country|city|area|building|street|...
  -- Optional linkage to OSM objects (type: n=nodes, w=ways, r=relations)
  osm_type      CHAR(1),
  osm_id        BIGINT,
  -- Optional geometry (e.g. boundary polygon, building footprint)
  geom          geometry(Geometry, 4326),
  center        geometry(Point, 4326),
  metadata      JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT address_nodes_slug_chk CHECK (slug = lower(slug)),
  CONSTRAINT address_nodes_osm_type_chk CHECK (osm_type IS NULL OR osm_type IN ('n','w','r'))
);

CREATE UNIQUE INDEX IF NOT EXISTS address_nodes_path_uq ON address_nodes (path);
CREATE UNIQUE INDEX IF NOT EXISTS address_nodes_sibling_slug_uq ON address_nodes (country_code, parent_id, slug);
CREATE INDEX IF NOT EXISTS address_nodes_parent_id_idx ON address_nodes (parent_id);
CREATE INDEX IF NOT EXISTS address_nodes_path_gist_idx ON address_nodes USING GIST (path);
CREATE INDEX IF NOT EXISTS address_nodes_geom_gist_idx ON address_nodes USING GIST (geom);

CREATE TABLE IF NOT EXISTS properties (
  id              BIGSERIAL PRIMARY KEY,
  address_node_id BIGINT NOT NULL REFERENCES address_nodes(id) ON DELETE RESTRICT,
  property_kind   TEXT NOT NULL, -- apartment|house|villa|office|...
  unit_number     TEXT,          -- apartment/unit number (if applicable)
  name            TEXT,          -- optional title (e.g. "JBC1 Apt 1206")
  full_address    TEXT NOT NULL, -- human readable address
  slug            TEXT,          -- optional for property detail pages
  location        geometry(Point, 4326),
  metadata        JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS properties_address_node_id_idx ON properties (address_node_id);
CREATE INDEX IF NOT EXISTS properties_location_gist_idx ON properties USING GIST (location);
CREATE INDEX IF NOT EXISTS properties_metadata_gin_idx ON properties USING GIN (metadata);

-- URL helper view: "/uae/dubai/jlt/jbc1"
CREATE OR REPLACE VIEW address_nodes_with_url AS
SELECT
  n.*,
  ('/' || replace(n.path::text, '.', '/')) AS url_path
FROM address_nodes n;

-- Fetch properties under a given node (node itself + descendants).
-- Example: SELECT * FROM get_properties_for_node('uae.dubai.jlt'::ltree);
CREATE OR REPLACE FUNCTION get_properties_for_node(node_path ltree)
RETURNS SETOF properties
LANGUAGE sql
STABLE
AS $$
  SELECT p.*
  FROM properties p
  JOIN address_nodes n ON n.id = p.address_node_id
  WHERE n.path <@ node_path;
$$;

COMMIT;
