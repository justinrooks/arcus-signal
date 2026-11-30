-- Signal diagnostic: use a private read-only session; see README.md.
-- Example synthetic geography; replace with approved test inputs.
-- Intersection only: no active window, consent, freshness or claim semantics.
WITH inputs AS (
    SELECT ARRAY['COC001','COZ245']::text[] AS ugc,
           613164810799939583::bigint AS h3_cell
)
SELECT s.id, s.current_revision_urn, s.state, s.event,
       s.ugc_codes && i.ugc AS ugc_matches,
       COALESCE(g.h3_resolution = 8 AND i.h3_cell = ANY(g.h3_cells), false) AS h3_matches
FROM arcus_series s
LEFT JOIN arcus_geolocation g ON g.series_id = s.id
CROSS JOIN inputs i
WHERE s.ugc_codes && i.ugc OR (g.h3_resolution = 8 AND i.h3_cell = ANY(g.h3_cells))
ORDER BY s.current_revision_sent DESC NULLS LAST
LIMIT 100;
-- H3 hex-to-signed-bigint example (not validation of H3 identity).
SELECT (get_byte(b,0)::bigint << 56) | (get_byte(b,1)::bigint << 48) |
       (get_byte(b,2)::bigint << 40) | (get_byte(b,3)::bigint << 32) |
       (get_byte(b,4)::bigint << 24) | (get_byte(b,5)::bigint << 16) |
       (get_byte(b,6)::bigint << 8)  | get_byte(b,7)::bigint AS h3_bigint
FROM (SELECT decode(lpad('88263680ebfffff',16,'0'),'hex') AS b) t;
