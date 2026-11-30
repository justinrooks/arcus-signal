-- Signal diagnostic: use a private read-only session; see README.md.
-- Replace the nil UUID placeholder with the approved weather-series ID.
WITH input AS (SELECT '00000000-0000-0000-0000-000000000000'::uuid AS series_id)
SELECT r.series_id, r.revision_urn, r.message_type, r.sent, r.received, r.referenced_urns
FROM alert_revisions r JOIN input i ON i.series_id = r.series_id
ORDER BY r.received DESC LIMIT 100;

WITH input AS (SELECT '00000000-0000-0000-0000-000000000000'::uuid AS series_id)
SELECT s.id, s.current_revision_urn, s.current_revision_sent, s.state, s.last_seen_active
FROM arcus_series s JOIN input i ON i.series_id = s.id;
