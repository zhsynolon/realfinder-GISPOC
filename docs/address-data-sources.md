# Address data sources + OSM extraction notes

You can model URLs with `address_nodes` (hierarchy) and show listings/units from `properties` under any URL node. The hard part is **getting complete address + unit data**.

## Reality check (especially “every apartment/unit”)

- **There is no free/open dataset that contains every apartment/unit address globally.**
- **OSM usually does not contain apartment/unit numbers** (and many buildings have no `addr:*` tags at all). OSM is great for **boundaries, streets, and many building footprints**, but not “complete registry of units”.
- If you need “every house + every apartment” for a city/country, that typically comes from **government cadastral/land registry / utility / postal datasets** or **commercial address providers**, usually with licensing and restrictions.

## Options to “fetch addresses globally”

### Paid / commercial (best coverage, licensing required)
If you need near-complete address coverage (country/city selectable), you typically buy:
- Global address datasets / geocoding: **HERE**, **TomTom**, **Google**, **Mapbox**
- Address validation / cleansing / postal reference: **Loqate**, **Melissa**, **Experian**, **Precisely**

These vendors can often provide “address objects” and hierarchical components, but terms usually restrict redistribution.

### Open / free (good for hierarchy + partial addressing; not complete units)
- **OpenStreetMap (OSM)**: best open global base for admin boundaries + many streets/buildings. Unit-level is incomplete.
- **OpenAddresses**: useful in some regions (varies widely by country; often not MENA; rarely includes apartments).
- **GeoNames / Natural Earth / GADM**: good for country/city/admin hierarchies (not buildings/units).

### Dubai / UAE specific
For Dubai, “complete building/unit addressing” typically requires official datasets. Look for:
- Dubai government/open data portals (admin boundaries, communities)
- Any official building identifier system (e.g., building codes) and land registry datasets (often licensed)

If you can’t license official/unit data, a common approach is:
- Use OSM for **hierarchy + building footprints**,
- Use your own inventory / partner feeds for **units/properties**.

## Can OSM give you “country -> city -> area -> building -> unit”?

### What OSM can give directly
- **Country / emirate / city / district boundaries** via `boundary=administrative` relations (with `admin_level`)
- **Neighbourhood/suburb/community polygons** sometimes exist, but quality varies
- **Buildings** via `building=*` (often as ways/relations)
- **Some addresses** via `addr:housenumber`, `addr:street`, `addr:city`, `addr:postcode`, sometimes `addr:unit`

### What OSM usually does *not* give directly
- A single explicit parent/child chain for every object (there is no universal “this building belongs to this neighbourhood” pointer).
- Reliable **building names** for every building (many are unnamed).
- Apartment/unit registries (floor + unit numbers) at scale.

So for an `address_nodes` hierarchy you generally **derive parent/child** using geometry.

## Recommended approach with OSM (works well for your 2-table design)

### 1) Use OSM for the hierarchy and buildings
Populate `address_nodes` from:
- **Administrative boundaries**: `boundary=administrative` relations for country/city/areas
- **Place polygons/points**: `place=city|town|suburb|neighbourhood` (availability varies)
- **Buildings**: `building=*` ways/relations (optionally include `name`, `ref`, `addr:*`)

### 2) Derive `parent_id` by spatial containment
Example logic (PostGIS):
- Assign each building to the **smallest containing area polygon** (neighbourhood/suburb/community)
- Assign each area polygon to the smallest containing city boundary
- Continue up to country

This is how you can produce the materialized `path` you want:
`uae.dubai.jlt.jbc1`

### 3) Store “units/properties” separately (your `properties` table)
This is the key design win:
- OSM gives you: “there is a building here”
- Your business/inventory gives you: “units/listings inside this building”

Then:
- URL `/uae/dubai/jlt/jbc1` → show `properties` where `address_node_id = (that building)`
- URL `/uae/dubai/jlt` → show `properties` where `address_node_id` is **any descendant building** of `jlt`

Your schema in this repo uses `ltree` so descendant queries are fast.

## Reducing “irrelevant bulk” from OSM dumps

OSM PBF extracts are noisy because they include everything (roads, POIs, landuse, etc). Typical strategies:

### A) Start from a regional extract, not planet
Use a city/country extract (e.g., from Geofabrik) and then cut to the bounding polygon for Dubai/JLT if needed.

### B) Filter by tags
Keep only what you need for your hierarchy + buildings:
- `boundary=administrative`
- `place=*`
- `building=*`
- `addr:*` tags

Tools commonly used:
- **osmium-tool** (`osmium tags-filter`, `osmium extract`)
- **osm2pgsql** or **imposm3** to load into PostGIS for spatial joins

### Alternative: build a local geocoder (Nominatim) and derive hierarchy from it
If you don’t want to manage boundary selection + spatial joins yourself, you can build a local **Nominatim** instance from OSM and then:
- for each building (or for each of your own property coordinates), call **reverse geocoding**
- use the returned `address` components (country/city/suburb/etc) to create/fill `address_nodes`

Tradeoffs:
- Pros: hierarchy logic is “pre-baked”
- Cons: Nominatim setup is heavy; still won’t magically provide apartment/unit registries.

### Small-area extracts via Overpass (good for prototyping)
Overpass API can fetch “just buildings + boundaries” for a small polygon (e.g., a community),
but it’s not ideal for whole-city bulk ingestion due to rate limits and timeouts.

### C) Build hierarchy via spatial joins (not via “explicit links”)
Because OSM doesn’t consistently encode “belongs-to”, you compute it:
- building centroid \(ST_PointOnSurface\) inside neighbourhood polygon
- neighbourhood polygon inside city polygon

## Why your sample OSM features look “flat”

Your sample GeoJSON objects only show `{"building":"yes"}`. That’s normal:
- Many buildings have **no address tags**
- Many have **no name**

So extracting “name, slug, parent_id” for *all* buildings from OSM is not possible without:
- accepting unnamed buildings (generate a code like `bldg-<osm_id>`)
- or enriching from a licensed dataset
- and deriving parent/child from geometry.
