# Operational observability

Signal-owned operational evidence, metric definitions and dashboard behavior. Domain and delivery authority remain in the [architecture specifications](../README.md#signal-owned-specifications). Metrics and debug previews are evidence, not authorization to mutate state or send a notification. This document describes source behavior, not a verified live deployment.

## Operator experience and current data derivation

The API passively serves the latest worker-computed stored snapshot through /v1/metrics and the dashboard pages: overview, models, installations, NWS, mesos and delivery. The worker refreshes the snapshot on startup and on a scheduled cadence. Rendering does not initiate new weather ingestion, AQI requests or notification sends. A missing snapshot returns 503; an existing stale snapshot can still render with a stale indication. Liveness is independent of pipeline health.

The [snapshot refresher](../../Sources/App/lib/OperatorDashboardSnapshotRefresher.swift) queries domain tables, durable handoff/claim state, timing and attempt records and dependency status; the standard refresh also observes Anvil. The [configuration](../../Sources/App/lib/OperatorDashboardConfig.swift) defines current cadences and presentation limits:

| Refresh group | Default | Evidence |
| --- | --- | --- |
| Fast | 30 s | AirNow status, NWS/SPC ingest, meso activity, handoff backlog, stuck claims, model readiness, recent debug and touched series. |
| Standard | 60 s | Anvil observation, stale active alerts, send no-ops, zero-candidate rate, H3 derivation. |
| Slow | 5 min | Pipeline latency, APNs delivery, installation growth/activity/targetability/footprint. |

Each group has its own refresh timestamp; overall generatedAt is not proof every group is equally current. Overview freshness threshold is 3 min and other pages 15 min; rolling operational metrics generally use 24 h. These are current Signal presentation policies, not SLOs or successor defaults. Other configured limits (105 s NWS ingest freshness, 5 min stuck claimed, 15 min stale-active grace, 24 h installation freshness, 6 h presence freshness, 180 d dormancy) are diagnostic policies, not replacement for [delivery eligibility](../device-enrollment.md#location-freshness-and-eligibility).

## Evidence boundaries

- Distinguish upstream observation, successful canonical ingest, durable intent, queue handoff, consumer execution, claim, APNs request/response, persisted outcome and physical receipt. Neither liveness nor enqueue success proves end-to-end delivery.
- A zero-candidate execution differs from no execution; a quiet delivery window differs from failed delivery. Missing or stale evidence stays unknown/unavailable rather than being inferred as zero or healthy.
- Measure original alert-driven flow separately from reconciliation, retries and provider latency. Retain sample population, time window and correlation boundaries, not just percentile values.
- Report domain facts from authoritative records; best-effort telemetry must not replace durable delivery claims, consent, canonical weather state or recovery obligations.

## Notification execution and meso metrics

`notification_send_attempts` records one bounded execution summary for NWS and meso send jobs, including candidate resolution/count, claims, sends, failures, retryable outcomes, and no-op reason. Meso send jobs also write best-effort `notification_debug` preview rows when no candidates match and candidate-specific composed copy after a successful ledger claim. This diagnostic telemetry does not replace the per-installation ledger as delivery and deduplication authority. Dashboard notification metrics retain all-kind totals and expose SPC meso counts and failure reasons by subject kind. Recent dashboard notification debug evidence reserves up to five of its 30 rows for SPC meso entries, with the remaining capacity filled by the newest entries from other subjects. Meso end-to-end delivery latency measures from the discussion first-seen timestamp to the first successful alert-driven delivery per product; products without a successful delivery are excluded. Meso eligible-candidate totals sum rows returned per send attempt after location freshness and authorization policy plus retry-owner filtering, so retries can count the same installation again; exclusions before the initial active, subscribed, preference-enabled, and H3-coverage query are not counted individually.

## AirNow dependency visibility

[Current air quality](../architecture/air-quality.md) owns product acquisition, normalization, caching and unavailable semantics. This section owns operational evidence, not measurement freshness.

The API records real AirNow fetch outcomes in the singleton
`airnow_dependency_status` row. The AirNow client preserves HTTP, transport,
missing-data, and decode classifications; the AQI provider determines whether
observations yield usable AQI. Cache hits do not write upstream health evidence.
API startup records disabled/unconfigured state without contacting AirNow.
The worker reads this row on the dashboard's fast-refresh lane; dashboard
rendering remains passive and `/health` is independent of AirNow.

Writes use a PostgreSQL transaction advisory lock. Latest outcome follows
completion time (including older-started fetches finishing last) with a stable
tie-breaker; late successes retain timestamp
watermarks and conservatively reset any interrupted failure streak. The record
contains bounded operational classifications and timing only, with no location,
device, AQI value, downstream error text, or API key. A telemetry write failure
warns without changing the public AQI result.

Healthy means the latest real outcome produced usable AQI. Other known outcomes
are Warning; absent evidence is Unknown. Critical requires at least two accepted
failure completions in a streak lasting 90 minutes (twice the AQI cache lifetime)
and no usable AQI in that interval. One failed attempt cannot age into Critical.
Idle time alone cannot promote transient failures. Equal-time updates count as
one failure observation. A subsequent usable result restores Healthy and clears
the failure streak.

## Primary alert pipeline latency

The primary latency sample runs from `alert_revisions.received` to the first original
alert-driven APNs attempt boundary. Send producers explicitly identify `alertDriven`
or `presenceReconciliation` origin in the queued payload; a winning ledger claim
persists that origin in `delivery_origin`. Legacy payloads and historical ledger rows
retain unknown origin and are excluded rather than heuristically classified or backfilled.

The job captures `first_apns_attempt_started_at` immediately before invoking the
sender and persists that captured value atomically with the ledger outcome, including
failed requests. Retries cannot create or replace it. The dashboard takes the minimum
original-path boundary per revision, giving at most one sample regardless of
installations or H3/UGC fan-out. Reconciliation, retry delay, and provider response
time do not contribute to its duration. Existing APNs outcome telemetry remains
separate. The dashboard's legacy `endToEndLatency.successfulRevisionCount` JSON field
now counts sampled revisions, including failed initial requests; its wire name is
preserved for compatibility. The primary rolling distribution exposes p50, p95, max,
and sample count, with p95 as the operational value. Stage distributions expose p50,
p95, and their own sample counts. Ordinary stages use the notification timing row
associated with the first qualifying APNs boundary; duplicate executions that did not
own that boundary are excluded. A persisted zero candidate count is the exception:
that execution contributes only stages it reached, even without an APNs boundary.

An in-flight original request has no persisted boundary until its outcome is recorded.
Process loss or outcome-write failure can leave its claim without timing. The dashboard
withholds a revision's sample while any original claim lacks timing, rather than using
a later known attempt as the first. Thus incomplete or abandoned original deliveries
can reduce sample coverage without fabricating a start or affecting delivery authority.

### Persisted stage timing

`target_pipeline_timings` records each identified target queue execution. A new
optional `targetExecutionId` is generated at each Redis handoff, retained on replay,
and keys the paired target boundaries. It is indexed by series/revision:
`queued_at` is captured immediately before Redis dispatch, `started_at` at dequeue,
and `h3_completed_at` captured after successful coverage persistence, before
notification intent creation in the same transaction. The captured completion is
written after the transaction commits, so a timing-storage failure cannot roll back
coverage or notification intent. UGC-only paths have no target row; point/cover-failure fallback retains a
target start but has no completed H3 stage. A failed first execution remains incomplete
rather than acquiring a completion from replay. The unique notification intent
records its creating target execution in immutable `source_target_execution_id`.
Duplicates and outbox replay cannot overwrite that association. Direct ingest UGC
intents retain nil; target-originated UGC fallback retains its execution identity
without fabricating an H3 completion. This is correlation, not delivery authority.

`notification_pipeline_timings` records the initial execution of each explicitly
alert-driven, unconstrained send payload. Its `delivery_attempt_id` is the existing
payload identity and matches `LOWER(notification_ledger.retry_owner_id)` when
cast to PostgreSQL UUID text (Swift UUID strings use uppercase). `queued_at`
is captured at notification Redis handoff, `started_at` at dequeue, and
`candidate_resolution_completed_at` with `candidate_count` immediately after the
H3/UGC candidate query,
before freshness gating, ledger claims, copy composition, or APNs. Zero-candidate
queries persist this boundary too, with no fabricated APNs endpoint. Reconciliation,
unknown-origin payloads, and queue retries cannot create initial execution evidence;
replay of the same payload cannot overwrite or fill missing first-execution stages.

Reuse `alert_revisions.received`, target and notification outbox `created` timestamps
for durable intent creation, and the existing qualifying ledger APNs boundary. Outbox
`dispatched`/`updated`/`completed` describe handoff acknowledgement or mutable state,
so they cannot replace the captured queue-entry/execution boundaries: a consumer can
start before the producer records acknowledgement. New queued payload fields are
optional for compatibility; missing historical queue-entry times remain unknown.

For the first qualifying APNs ledger row, join its retry owner to its notification
stage row, then join that row's `source_target_execution_id` to the target timing's
`execution_id`. Never substitute another target execution by revision. The selected
H3 intent can come from a faster concurrent duplicate rather than the first starter.
Missing identity or timing leaves the target duration unavailable. Derive:

| Duration | Persisted boundaries |
|---|---|
| Initial handoff | revision receipt → applicable target/send queue entry (outbox creation additionally separates intent delay) |
| Target queue wait | target queue entry → target start |
| H3/target processing | target start → H3 completion |
| Notification handoff | H3 completion → send queue entry; for direct UGC, revision receipt → send queue entry |
| Notification queue wait | send queue entry → send start |
| Candidate resolution | send start → candidate resolution completion |
| Notification preparation/APNs handoff | candidate resolution completion → first qualifying ledger APNs start |
| Total pipeline | revision receipt → first qualifying ledger APNs start |

Use the existing primary-sample completeness rules when choosing the first APNs row.
Keep that row's execution stages together; independent minima across send attempts
can splice unrelated H3/UGC paths. For zero-candidate analysis, use stage rows directly
without requiring a ledger join. Missing boundaries yield unavailable durations,
and UGC's H3 duration is not applicable. Timing rows cascade with series deletion. Stage writes are best-effort operational
evidence: failures warn and allow delivery to continue, leaving boundaries unavailable.
They do not grant delivery authority or change APNs retry behavior.

## Diagnostic access and privacy

The [operator controller](../../Sources/App/Controllers/OperatorDashboardController.swift) and [ledger diagnostics](../../Sources/App/Controllers/NotificationsController.swift) do not enforce controller-level authorization in the inspected code. Deployment perimeter/access policy is unverified. See [operator authority review #378](https://github.com/justinrooks/arcus-signal/issues/378). This is a source-level review finding, not evidence of public exposure. Treat metrics, debug content and logs as private operational data. The dashboard footprint is a coarse aggregate, not a location-tracking interface. Do not export installation identifiers, credentials, full APNs tokens, precise location or raw diagnostic data into public reports; use bounded sanitized evidence. Existing [API reference](../api-endpoints.md) distinguishes operator interfaces from client contracts.

## Forge direction (owner-approved vision)

Retain a broadly similar operational dashboard experience: overview plus useful drill-downs into models, installations/usage, NWS, SPC meso and delivery. Improve how its data is driven and derived rather than reproduce Signal's custom refresh, SQL aggregation, timing tables, polling and HTML renderer. OpenTelemetry is the agreed instrumentation direction for the .NET successor: evaluate correlated traces, metrics and structured logs at service and background-work boundaries, with bounded dimensions and redaction. Use durable domain records for business truth and auditable state transitions, and appropriate projections/aggregation for operational queries. Tracing cannot replace ledger/claim authority or guarantee completeness under sampling or exporter failure. Preserve the distinction between observed, missing, stale and ambiguous evidence and the meaning of latency populations; correlate the actual execution rather than synthesizing stages from unrelated attempts.

Improve dependency readiness and real upstream health evidence; keep telemetry collection/aggregation failure distinct from product failure. Intentional operator authorization, least privilege and privacy-preserving aggregate reporting are requirements. Evaluate useful service-level indicators, alert policies, retention, sampling, telemetry backend, dashboard technology and projection ownership during Forge design; do not prescribe the current refresh cadence, table layout, exact percentile computation, host topology or UI implementation. This is successor direction, not an approved implementation plan or assertion of migration/deployment.

## Evidence

- [Snapshot model](../../Sources/App/Models/API/OperatorDashboardSnapshotResponse.swift), [store](../../Sources/App/lib/OperatorDashboardSnapshotStore.swift), [page renderer](../../Sources/App/lib/OperatorDashboardPageRenderer.swift), [dashboard tests](../../Tests/AppTests/OperatorDashboardTests.swift), [handoff tests](../../Tests/AppTests/OperatorDashboardHandoffTests.swift).
- [Model artifact tests](../../Tests/AppTests/OperatorDashboardPressureArtifactTests.swift), [Anvil renderer tests](../../Tests/AppTests/OperatorDashboardAnvilRendererTests.swift), [AirNow dependency status](../../Sources/App/AirQuality/AirNowDependencyStatus.swift), [AirNow tests](../../Tests/AppTests/AirNowDependencyTests.swift).
- [Meso activity tests](../../Tests/AppTests/OperatorDashboardMesoActivityTests.swift), [targetable coverage tests](../../Tests/AppTests/OperatorDashboardTargetableCoverageTests.swift), [installation activity tests](../../Tests/AppTests/OperatorDashboardInstallationActivityTests.swift), [growth tests](../../Tests/AppTests/OperatorDashboardInstallationGrowthTests.swift).
- [Notification delivery boundary tests](../../Tests/AppTests/NotificationSendJobDeliveryBoundaryTests.swift) and [timing failure support](../../Tests/AppTests/PipelineTimingFailureSupport.swift) cover the separation of execution evidence from delivery state.

Source and regression evidence referenced; no newly executed tests or live telemetry collected.
