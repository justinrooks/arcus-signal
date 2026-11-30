-- Signal diagnostic: use a private read-only session; see README.md.
-- Composed preview/candidate evidence, without private copy or installation IDs.
SELECT d.created, COALESCE(d.subject_kind, CASE WHEN d.series_id IS NOT NULL THEN 'nws' ELSE 'unknown' END) AS kind,
       COALESCE(d.subject_id, d.series_id::text) AS product_id,
       COALESCE(d.subject_revision_id, d.revision_urn) AS revision_id,
       d.record_kind, d.mode, d.reason,
       l.status AS ledger_status, l.apns_error_code
FROM notification_debug d
LEFT JOIN notification_ledger l ON l.id = d.notification_ledger_id
ORDER BY d.created DESC
LIMIT 100;

SELECT COALESCE(subject_kind, CASE WHEN series_id IS NOT NULL THEN 'nws' ELSE 'unknown' END) AS kind,
       record_kind, mode, COUNT(*) AS records
FROM notification_debug
WHERE created >= NOW() - INTERVAL '24 hours'
GROUP BY 1,2,3 ORDER BY 1,2,3;
