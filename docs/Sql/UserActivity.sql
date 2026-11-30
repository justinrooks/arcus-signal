-- Signal diagnostic: use a private read-only session; see README.md.
-- UTC daily facts; not distinct people or location evidence.
SELECT activity_date, COUNT(*) AS dau, MAX(created_at) AS latest_capture
FROM installation_activity_daily
WHERE activity_date >= (CURRENT_TIMESTAMP AT TIME ZONE 'UTC')::date - 13
GROUP BY activity_date ORDER BY activity_date DESC;

-- Calendar-month active installations, not rolling 30-day activity.
SELECT COUNT(DISTINCT installation_id) AS mau
FROM installation_activity_daily
WHERE activity_date >= date_trunc('month', CURRENT_TIMESTAMP AT TIME ZONE 'UTC')::date
  AND activity_date < (date_trunc('month', CURRENT_TIMESTAMP AT TIME ZONE 'UTC') + INTERVAL '1 month')::date;
