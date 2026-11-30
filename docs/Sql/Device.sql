-- Signal diagnostic: use a private read-only session; see README.md.
-- These aggregate indicators are not a complete eligibility decision.
SELECT i.apns_environment, i.location_auth,
       i.is_active, i.is_subscribed, i.location_sharing_enabled,
       i.meso_notifications_enabled,
       (i.consent_revision IS NOT NULL) AS promoted,
       (i.apns_device_token <> '') AS has_binding,
       COALESCE(p.captured_at >= NOW() - INTERVAL '24 hours', false) AS within_hard_cutoff,
       COALESCE(p.captured_at > i.location_evidence_not_before,
                p.captured_at IS NOT NULL AND i.location_evidence_not_before IS NULL) AS after_fence,
       COALESCE(p.cell_scheme = 'h3' AND p.h3_resolution = 8 AND p.h3_cell IS NOT NULL, false) AS has_h3_shape,
       COUNT(*) AS installations
FROM device_installations i
LEFT JOIN device_presence p ON p.installation_id = i.installation_id
GROUP BY 1,2,3,4,5,6,7,8,9,10,11
ORDER BY installations DESC;
-- Actual matching, freshness policy, claim ownership and post-claim checks
-- remain in the application; this is an aggregate diagnostic only.
