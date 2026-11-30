-- Signal diagnostic: use a private read-only session; see README.md.
-- Distinct populations. Do not combine these counts into a delivery rate.
-- Ledger terminal outcomes: sent means APNs accepted + persisted, not receipt.
SELECT COALESCE(subject_kind, CASE WHEN series_id IS NOT NULL THEN 'nws' ELSE 'unknown' END) AS kind,
       mode, reason, COALESCE(freshness_state, 'legacy_unknown') AS freshness,
       status, COUNT(*) AS claims
FROM notification_ledger
WHERE completed_at >= NOW() - INTERVAL '24 hours'
  AND status IN ('sent','failed')
GROUP BY 1,2,3,4,5 ORDER BY claims DESC;

-- Recorded NWS candidate-level misses only; hard SQL cutoff is not individually recorded.
SELECT mode, reason, freshness_state, permission_mode, miss_reason, COUNT(*) AS recorded_misses
FROM notification_missed_decisions
WHERE created >= NOW() - INTERVAL '24 hours' AND miss_reason = 'stale_location'
GROUP BY 1,2,3,4,5 ORDER BY recorded_misses DESC;

-- Execution population includes retries; not distinct installations or products.
SELECT COALESCE(subject_kind, CASE WHEN series_id IS NOT NULL THEN 'nws' ELSE 'unknown' END) AS kind,
       outcome, no_op_reason, candidate_resolution_reached, COUNT(*) AS executions,
       SUM(candidate_count) AS reported_candidates, SUM(claimed_count) AS reported_claims,
       SUM(sent_count) AS reported_sends, SUM(failed_count) AS reported_failures
FROM notification_send_attempts
WHERE attempted_at >= NOW() - INTERVAL '24 hours'
GROUP BY 1,2,3,4 ORDER BY executions DESC;
