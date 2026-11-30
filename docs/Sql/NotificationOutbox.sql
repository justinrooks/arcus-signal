-- Signal diagnostic: use a private read-only session; see README.md.
-- Handoff state, not proof of consumer completion.
SELECT COALESCE(o.subject_kind, CASE WHEN o.series_id IS NOT NULL THEN 'nws' ELSE 'unknown' END) AS kind,
       COALESCE(o.subject_id, o.series_id::text) AS product_id,
       COALESCE(o.subject_revision_id, o.revision_urn) AS revision_id,
       o.mode, o.reason, o.state, o.attempts, o.available_at, o.created, o.updated,
       (o.last_error IS NOT NULL) AS has_error
FROM notification_outbox o
ORDER BY o.created DESC NULLS LAST
LIMIT 100;
