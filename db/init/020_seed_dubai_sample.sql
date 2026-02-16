BEGIN;

-- Sample hierarchy:
-- /uae
-- /uae/dubai
-- /uae/dubai/jlt
-- /uae/dubai/jlt/jbc1

INSERT INTO address_nodes (id, country_code, parent_id, name, slug, level, path, node_kind)
VALUES
  (1, 'ae', NULL, 'United Arab Emirates', 'uae', 0, 'uae', 'country'),
  (2, 'ae', 1,    'Dubai',               'dubai', 1, 'uae.dubai', 'city'),
  (3, 'ae', 2,    'Jumeirah Lake Towers','jlt',   2, 'uae.dubai.jlt', 'area'),
  (4, 'ae', 3,    'Jumeirah Business Center 1', 'jbc1', 3, 'uae.dubai.jlt.jbc1', 'building')
ON CONFLICT (id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('address_nodes','id'), (SELECT COALESCE(MAX(id), 1) FROM address_nodes));

INSERT INTO properties (id, address_node_id, property_kind, unit_number, name, full_address, slug, metadata)
VALUES
  (1, 4, 'apartment', '1206', 'JBC1 Apt 1206', 'Jumeirah Business Center 1, JLT, Dubai, UAE - Unit 1206', 'jbc1-1206', '{"beds": 1, "baths": 1}'),
  (2, 4, 'apartment', '1803', 'JBC1 Apt 1803', 'Jumeirah Business Center 1, JLT, Dubai, UAE - Unit 1803', 'jbc1-1803', '{"beds": 2, "baths": 2}'),
  (3, 4, 'office',    '07-12','JBC1 Office 07-12', 'Jumeirah Business Center 1, JLT, Dubai, UAE - Office 07-12', 'jbc1-07-12', '{"area_sqm": 120}')
ON CONFLICT (id) DO NOTHING;

SELECT setval(pg_get_serial_sequence('properties','id'), (SELECT COALESCE(MAX(id), 1) FROM properties));

COMMIT;
