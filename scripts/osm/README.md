# OSM filtering (optional helper)

If you already have OSM dumps, you can reduce size by filtering to only the tags relevant for:
- boundaries (country/city/area)
- place nodes (city/suburb/neighbourhood)
- buildings (+ any `addr:*` tags if present)

## Example (requires `osmium-tool`)

```bash
# Filter to boundaries + places + buildings + address-tagged objects
osmium tags-filter input.osm.pbf \
  r/boundary=administrative \
  n/place=city,town,village,suburb,neighbourhood \
  w/building \
  r/building \
  n/addr:housenumber w/addr:housenumber r/addr:housenumber \
  -o filtered.osm.pbf
```

After filtering, you still need to **derive parent/child** by loading the geometries into PostGIS and running spatial containment logic.
