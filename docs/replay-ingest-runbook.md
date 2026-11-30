# Replay Ingest Runbook

Use this runbook to manually exercise the NWS ingest pipeline with a known fixture:

- Fixture: `Fixtures/NWSReplay/nws-series-geometry-v1.json`
- Revisions:
  - `urn:oid:2.49.0.1.840.0.replay.alert.001` (`Alert`)
  - `urn:oid:2.49.0.1.840.0.replay.alert.002` (`Update`, references `.001`)

## 1) Prerequisites

1. Use disposable, isolated nonproduction PostgreSQL and Redis with no production installations, credentials or routing. Do not replay fixtures into production.
2. Run migrations and API/worker processes; verify `ingest`, `target` and `send` consumers. Disable or isolate actual APNs delivery.
3. Start with a clean fixture-specific baseline. This fixture has fixed March 2026 timestamps, so at later evaluation times it is historical/terminal. It verifies lineage, accepted geometry and idempotency, not active alert collection membership or successful notification delivery. Use a separate controlled integration fixture for active delivery tests.

## 2) Trigger replay ingest

```bash
curl -i -X POST http://localhost:8080/v1/dev \
  -H "Content-Type: application/json" \
  -d '{
    "fixtureName": "nws-series-geometry-v1",
    "runLabel": "manual-replay-001"
  }'
```

Expected response:

- HTTP `202 Accepted`
- JSON body with `status=accepted` and `source=fixture`
- 202 acknowledges enqueue only. Wait for the specific ingest run and target processing evidence before evaluating persistence; verify the run label, not unrelated scheduled ingestion.

## 3) Verify ingestion rows

```sql
SELECT revision_urn, series_id, message_type, sent, referenced_urns
FROM alert_revisions
WHERE revision_urn IN (
  'urn:oid:2.49.0.1.840.0.replay.alert.001',
  'urn:oid:2.49.0.1.840.0.replay.alert.002'
)
ORDER BY sent;
```

Expected:

- 2 rows (one for each revision)
- both map to the same `series_id`
- `.002` references `.001`

## 4) Verify series snapshot

```sql
WITH replay_series AS (
  SELECT DISTINCT series_id
  FROM alert_revisions
  WHERE revision_urn IN (
    'urn:oid:2.49.0.1.840.0.replay.alert.001',
    'urn:oid:2.49.0.1.840.0.replay.alert.002'
  )
)
SELECT id, current_revision_urn, current_revision_sent, state, last_seen_active
FROM arcus_series
WHERE id IN (SELECT series_id FROM replay_series);
```

Expected:

- 1 row
- `current_revision_urn = urn:oid:2.49.0.1.840.0.replay.alert.002`

## 5) Verify outbox behavior

```sql
SELECT revision_urn, series_id, attempt_count, dispatched, completed, result, last_error
FROM target_dispatch_outbox
WHERE revision_urn IN (
  'urn:oid:2.49.0.1.840.0.replay.alert.001',
  'urn:oid:2.49.0.1.840.0.replay.alert.002'
)
ORDER BY revision_urn;
```

Expected on a fresh first replay:

- one target intent for `.001` and one for the advancing `.002`, both polygon-bearing revisions
- `attempt_count >= 1` and `dispatched IS NOT NULL` after successful handoff; neither proves target completion
- inspect `completed`/`result` separately; even `succeeded` on a superseded target does not prove its geometry was persisted
- `.001` cannot overwrite the current `.002` coverage. A new/update send intent does not imply a delivery claim or APNs request for a historical/terminal product.

## 6) Verify geolocation persistence

```sql
WITH replay_series AS (
  SELECT DISTINCT series_id
  FROM alert_revisions
  WHERE revision_urn IN (
    'urn:oid:2.49.0.1.840.0.replay.alert.001',
    'urn:oid:2.49.0.1.840.0.replay.alert.002'
  )
)
SELECT series_id, h3_resolution, cardinality(h3_cells) AS h3_count, geometry_hash, h3_hash, created, updated
FROM arcus_geolocation
WHERE series_id IN (SELECT series_id FROM replay_series);
```

Expected:

- 1 row for the replay series
- non-empty `h3_cells`
- populated hashes, resolution 8, accepted geometry from `.002` only; compare the actual stored geometry to the fixture's second polygon (do not infer correctness from count/hash alone)
- valid empty covers or classified fallback are legitimate in other fixtures; this polygon fixture expects supported nonempty coverage

## 7) Verify idempotency by replaying again

Replay same fixture again with a new run label:

```bash
curl -i -X POST http://localhost:8080/v1/dev \
  -H "Content-Type: application/json" \
  -d '{
    "fixtureName": "nws-series-geometry-v1",
    "runLabel": "manual-replay-002"
  }'
```

Check no duplicate revisions:

```sql
SELECT revision_urn, count(*) AS c
FROM alert_revisions
WHERE revision_urn IN (
  'urn:oid:2.49.0.1.840.0.replay.alert.001',
  'urn:oid:2.49.0.1.840.0.replay.alert.002'
)
GROUP BY revision_urn
ORDER BY revision_urn;
```

Expected:

- count remains `1` per revision URN; same series and canonical revision, no new intents for the duplicate revisions
- existing pending handoff may recover; this is not a promise that queue executions or telemetry never repeat
- duplicate replay does not repair already lost consumer work, refresh revision state, or guarantee successful APNs delivery

## Scope and successor considerations

See [NWS lifecycle](architecture/alert-lifecycle.md), [delivery recovery](architecture/notification-delivery.md) and [SQL diagnostic guide](Sql/README.md). For a clean rerun use a disposable isolated database rather than deleting selected production rows. Preserve deterministic fixtures, authenticated input, negative cases and observed state transitions for Forge; extend controlled synthetic testing later. Do not port direct presence mutation or manual schema resets as operational tests. No live replay executed during documentation recovery.


