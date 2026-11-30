# Arcus Signal Server Architecture

## Purpose

Arcus Signal ingests NWS alert revisions, targets eligible installations by H3 or UGC coverage, and sends APNs notifications. This document describes the implemented runtime, persistence boundaries, and delivery guarantees. It is the living architecture reference; [epics-stories.md](epics-stories.md) is historical planning.

## Runtime ownership

- **API (`Run`)** configures HTTP routes and API-scoped Storm Setup/Anvil dependencies. [`configure(_:mode:)`](../Sources/App/configure.swift) calls [`installAPIRequestDependencies(on:)`](../Sources/App/StormSetup/APIDependencyComposition.swift) once for `.api`; this establishes the request graph without starting queue consumers or schedulers.
- **Worker (`RunWorker`)** configures APNs, queue settings, worker-only routes, schedules, and queues. [`configure(_:mode:)`](../Sources/App/configure.swift) installs [`WorkerRuntime`](../Sources/App/Worker/WorkerRuntime.swift), whose `startWorkerRuntime(on:)` starts consumers for the configured lanes and the scheduled jobs.
- Both processes share PostgreSQL and Redis/Vapor Queues. The API does not deliver APNs notifications; APNs setup and send execution are worker-owned.

### Queue topology

[`ArcusQueueLane`](../Sources/App/Worker/ArcusQueueLane.swift) defines the `ingest`, `target`, `send`, and `model-artifacts` lanes. Worker configuration applies the same `QUEUE_WORKER_COUNT` to Vapor Queues, with a minimum and default of `1`, through [`configureWorkerQueueSettings(on:)`](../Sources/App/configure.swift). Before any consumer or schedule starts, [`WorkerRuntime`](../Sources/App/Worker/WorkerRuntime.swift) atomically returns abandoned registered model-artifact jobs to waiting while preserving and reporting unknown or malformed entries; failed reconciliation shuts the worker down. After successful reconciliation, `WorkerRuntime` starts consumers for every lane.

## Storm Setup and atmospheric evidence

See [Storm Setup](architecture/storm-setup.md) for Signal's orchestration and viability interpretation, the Anvil computation boundary, canonical ingredient authority and evidence acceptance. [HRRR pressure profiles](hrrr-pressure-profile.md) owns acquisition, exact-cycle terrain-aware profile preparation, validated artifact warming and recovery. The API consumes prepared pressure artifacts; worker preparation and cache reclamation remain separate responsibilities.

## AirNow dependency visibility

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

## SPC mesoscale coverage

See [SPC mesoscale discussions](architecture/mesoscale-discussions.md) for product identity, canonical acceptance, coverage policy, bidirectional discovery, delivery ownership, recovery and controlled synthetic testing. Signal's production meso delivery is owner-reported enabled and working; the gate still defaults disabled.

## NWS alert identity and lifecycle

See [NWS alert identity, lifecycle and coverage](architecture/alert-lifecycle.md) for the canonical series/revision model, reference convergence, ingestion acceptance, lifecycle, client visibility, geographic coverage policy and consistency guarantees. This specification owns NWS weather-event behavior; runtime and delivery mechanics remain here until their dedicated reviews.

## Delivery pipeline

```text
NWS ingest
  -> geometry present: target-dispatch intent -> target queue handoff -> H3 target processing
  -> nil or point geometry: UGC notification-dispatch intent -> send queue handoff
  -> point geometry: both paths above
  -> target processing: notification-dispatch intent -> send queue handoff
authoritative installation/presence transition
  -> presence-reconciliation intent -> target queue handoff -> active-alert lookup
  -> installation-constrained send queue handoff
  -> delivery-eligible installation (fresh or degraded) -> ledger claim
  -> candidate-specific copy composition -> APNs send and ledger completion
  -> retryable APNs/transport failure -> retrying ledger state -> bounded send-queue retry
```

The arrows are distinct boundaries. A durable intent, successful queue enqueue, job completion, APNs completion, debug copy, and attempt telemetry are not interchangeable evidence.

## Dispatch intents and queue handoff

### Target dispatch

[`NWSIngestPersistence.enqueueTargetDispatchOutboxIfNeeded(...)`](../Sources/App/Services/NWSIngestPersistence.swift) writes one `target_dispatch_outbox` row for a geometry-bearing revision. [`CreateTargetDispatchOutbox`](../Sources/App/Migrations/CreateTargetDispatchOutbox.swift) enforces `UNIQUE(revision_urn)`.

[`IngestNWSAlertsJob.dispatchPendingTargetJobs(...)`](../Sources/App/Jobs/IngestNWSAlertsJob.swift) selects rows without `dispatched`, enqueues `TargetEventRevisionJob`, and then sets `dispatched`, increments `attempt_count`, and records any enqueue error. This outbox represents target-job queue handoff only. A `dispatched` row is not evidence that the target consumer completed; if database update fails after enqueue, a later drain can enqueue the job again.

See [revision-bound coverage and transactional consistency](architecture/alert-lifecycle.md#transactional-consistency-and-recovery) for shared series locking, invalidation on canonical advancement, supported coverage acceptance and mixed-revision send protection. Queue handoff is separate from coverage acceptance.

### Notification dispatch

See [notification delivery and recovery](architecture/notification-delivery.md#durable-notification-dispatch-and-queue-handoff) for generalized subject identity, durable intent, leased handoff and replay policy.

Meso has [separately gated dispatch and recovery](architecture/mesoscale-discussions.md#recovery-and-verification).

### Independent NWS handoff recovery

See [independent NWS handoff recovery](architecture/notification-delivery.md#independent-nws-handoff-recovery) for bounded drain, recovery opportunities and limitations.

### Presence reconciliation

See [notification targeting and location reconciliation](architecture/notification-targeting.md) for candidate matching, meaningful transitions, transactional intent, recoverable target-lane handoff, current active-alert discovery and installation-constrained send convergence. The ordinary send lane remains the delivery authority; reconciliation does not send directly.

### Queue retries and replay limits

Production dispatches generally default to zero queue retries. See [delivery retry ownership](architecture/notification-delivery.md#retry-ownership-and-bounded-recovery) for explicit NWS/meso send retries and replay limitations. Reconciliation has [its own bounded retries](architecture/notification-targeting.md#durable-reconciliation-intent); PressureArtifactFailureCompletionJob uses its configured completion schedule on the model-artifacts lane.

## Candidate selection, claim, and APNs delivery

See [targeting and reconciliation](architecture/notification-targeting.md) for discovery and [notification delivery and recovery](architecture/notification-delivery.md) for ledger authority, execution, copy, APNs, failure and retry semantics.

See [meso bidirectional detection and delivery policy](architecture/mesoscale-discussions.md#bidirectional-detection-and-delivery-policy) for discussion-specific claim, eligibility and discovery rules.

`notification_send_attempts` records one bounded execution summary for NWS and meso send jobs, including candidate resolution/count, claims, sends, failures, retryable outcomes, and no-op reason. Meso send jobs also write best-effort `notification_debug` preview rows when no candidates match and candidate-specific composed copy after a successful ledger claim. This diagnostic telemetry does not replace the per-installation ledger as delivery and deduplication authority. Dashboard notification metrics retain all-kind totals and expose SPC meso counts and failure reasons by subject kind. Recent dashboard notification debug evidence reserves up to five of its 30 rows for SPC meso entries, with the remaining capacity filled by the newest entries from other subjects. Meso end-to-end delivery latency measures from the discussion first-seen timestamp to the first successful alert-driven delivery per product; products without a successful delivery are excluded. Meso eligible-candidate totals sum rows returned per send attempt after location freshness and authorization policy plus retry-owner filtering, so retries can count the same installation again; exclusions before the initial active, subscribed, preference-enabled, and H3-coverage query are not counted individually.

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

## Guarantees and explicit gaps

- The ledger provides a database-enforced, at-most-one claim boundary for `(installation_id, series_id, revision_urn)`.
- It does **not** guarantee exactly-once APNs delivery or eventual delivery. A process loss or cancellation after a claim can leave it `claimed`; an unknown APNs outcome cannot safely be inferred from the claim; exhausted or terminally classified rows remain `failed`.
- Bounded APNs retry covers classified transient send outcomes only. General queue replay after consumer failure, abandoned-claim recovery, and a stored-payload redesign remain deferred reliability work. They are not implemented by the outboxes, ledger, Swift concurrency, or `Sendable`.

## Deployment and client-retirement gate

Before any SkyAware WatchEngine notification producer is removed, a deployed Arcus Signal release must show:

- presence-reconciliation intents are created for meaningful transitions, drain without a growing ready/dead backlog, and retain bounded failure metadata;
- reconciliation logs show plausible match and constrained-dispatch counts for H3 and UGC traffic without repeated exhaustion;
- constrained send-attempt telemetry reaches candidate resolution and records expected delivered, previously-claimed, stale, and zero-candidate outcomes;
- ledger rows confirm one `(installation_id, series_id, revision_urn)` claim across alert-driven and location-driven discovery, with failed or abandoned claims investigated under the existing delivery limitations.

Passing tests establishes release readiness, not production validation. Client WatchEngine removal is a separate campaign and is prohibited until these deployed observations succeed.

## Recovered owner map

| Concern | Current owner and invariant |
|---|---|
| API dependency graph | [`installAPIRequestDependencies(on:)`](../Sources/App/StormSetup/APIDependencyComposition.swift) constructs and stores the API request graph once. |
| Worker lifecycle | [`configure(_:mode:)`](../Sources/App/configure.swift) and [`WorkerRuntime`](../Sources/App/Worker/WorkerRuntime.swift) own worker configuration, consumers, schedules, and APNs setup. |
| NWS persistence and target intent | [`NWSIngestPersistence`](../Sources/App/Services/NWSIngestPersistence.swift) owns the ingest transaction script and target-dispatch intent creation. |
| Target queue handoff | [`IngestNWSAlertsJob`](../Sources/App/Jobs/IngestNWSAlertsJob.swift) drains `target_dispatch_outbox`. |
| H3/UGC targeting orchestration | [`TargetEventRevisionJob`](../Sources/App/Jobs/TargetEventRevisionJob.swift) and [`DispatchAgent`](../Sources/App/lib/DispatchAgent.swift) preserve targeting and notification-dispatch behavior. |
| Presence transition and durable intent | [`DeviceController`](../Sources/App/Controllers/DeviceController.swift), [`PresenceReconciliationTrigger`](../Sources/App/Infrastructure/Notifications/PresenceReconciliationTrigger.swift), and [`PresenceReconciliationOutboxStore`](../Sources/App/Models/Notification/PresenceReconciliationOutboxStore.swift) own meaningful-transition policy and transactional intent persistence. |
| Installation-to-alert reconciliation | [`DispatchPresenceReconciliationScheduledJob`](../Sources/App/Jobs/DispatchPresenceReconciliationScheduledJob.swift) and [`ReconcileInstallationAlertsJob`](../Sources/App/Jobs/ReconcileInstallationAlertsJob.swift) own durable target-lane handoff, latest-presence lookup, and constrained send dispatch. |
| Candidate selection | [`NotificationCandidateStore`](../Sources/App/Models/Notification/NotificationCandidateStore.swift) owns H3/UGC candidate queries. |
| Delivery claim/completion | [`NotificationDeliveryStore`](../Sources/App/Models/Notification/NotificationDeliveryStore.swift) owns atomic ledger claim and terminal completion persistence. |
| Copy composition | [`NotificationEngine`](../Sources/App/Infrastructure/Notifications/NotificationEngine.swift) owns send-time notification wording. |
| Storm Setup attempts/policy | [`StormSetupProvider`](../Sources/App/StormSetup/StormSetupProvider.swift), [`AnvilProfilePreviewProvider`](../Sources/App/StormSetup/AnvilProfilePreviewProvider.swift), and [`AnvilProfileAnalysisProvider`](../Sources/App/StormSetup/AnvilProfileAnalysisProvider.swift) own the recovered request/attempt seams. |

## Supporting evidence

The recovered boundaries are characterized by [`NWSIngestPersistenceFlowTests.swift`](../Tests/AppTests/NWSIngestPersistenceFlowTests.swift), [`TargetEventRevisionJobFallbackTests.swift`](../Tests/AppTests/TargetEventRevisionJobFallbackTests.swift), [`LocationDrivenAlertReconciliationFlowTests.swift`](../Tests/AppTests/LocationDrivenAlertReconciliationFlowTests.swift), [`NotificationSendJobCandidateQueryTests.swift`](../Tests/AppTests/NotificationSendJobCandidateQueryTests.swift), [`NotificationSendJobDeliveryBoundaryTests.swift`](../Tests/AppTests/NotificationSendJobDeliveryBoundaryTests.swift), [`NotificationLedgerFreshnessPersistenceTests.swift`](../Tests/AppTests/NotificationLedgerFreshnessPersistenceTests.swift), [`APIDependencyCompositionTests.swift`](../Tests/AppTests/APIDependencyCompositionTests.swift), [`StormSetupProviderTests.swift`](../Tests/AppTests/StormSetupProviderTests.swift), and [`StormSetupAnvilEvidencePolicyTests.swift`](../Tests/AppTests/StormSetupAnvilEvidencePolicyTests.swift).

## Device installation authority

Installation identity is independent of credential authority, APNs binding, consent and presence. See [Installation identity, enrollment and authenticated device writes](device-enrollment.md) for the canonical enrollment and authority contract across v1–v4, serialization guarantees, temporary compatibility, and recovery safeguards. Claimed installations reject all v1 mutations; enrollment and every client device mutation serialize at the installation UUID, including before a delivery row exists.

## V3 installation consent

See [accepted consent and location evidence](device-enrollment.md#accepted-consent) for monotonic acceptance, the irreversible protocol floor, geographic revocation/restoration fencing, freshness policy and downstream privacy enforcement. The current contract clears geographic evidence on effective location permission transitions while retaining the capture watermark. Delivery claims do not override current accepted consent; post-claim rechecks apply before APNs, including retries.

## Surface cache reclamation

The worker runs `CleanupSurfaceCachesScheduledJob` every 60 seconds for the configured `grib-subsets` and `sampled-snapshots` roots only. Each root retains an incremental traversal cursor between passes, examines at most 500 filesystem entries per pass, and reads at most 1 MiB of metadata per candidate. Restart begins a new sweep. Expiry comes from the existing decoded record; removal requires expiry and metadata modification time to be at least ten minutes old. Grace affects deletion only; request freshness checks are unchanged. Unknown, malformed, unreadable, symlinked, or mismatched identities are retained. Cleanup uses descriptor-relative directory traversal without following symlinks and removes empty identity directories after unlinking recognized files. An interrupted publication can leave a body without metadata: only canonical HRRR surface identities with a regular, GRIB2-framed body and confirmed absent sidecar are reclaimed by modification age after the configured GRIB retention duration plus grace. Malformed, unreadable, or symlinked sidecars and unknown body/path formats remain untouched; orphan recognition reads only the eight-byte header and four-byte trailer.

`SurfaceCacheFileLease` defines the cooperative filesystem contract: one permanent root operation lock serializes cache filesystem operations and cleanup; 64 permanent reader-lock stripes protect GRIB result lifetimes. Stable hashing makes the stripes identical across processes. GRIB lookup/publication acquires a shared reader lease before releasing the operation lock; `HrrrFieldSampler` explicitly retains it through asynchronous sampling. Cleanup takes the operation lock and a nonblocking exclusive reader lease, skipping busy stripes. Existing invalidation also skips pinned files. Writers may atomically replace bytes for the same source identity while readers are pinned; cleanup cannot unlink those paths. Snapshot reads materialize their value before releasing the operation lock. No lock waits occupy the bounded filesystem executor; request lock acquisition retries cooperatively and honors cancellation. Lock files must never be deleted while participants run, since replacing a lock inode breaks coordination. There are at most 65 lock files per root.

For a stable tree of N entries, a sweep needs at most `ceil((N + 1) / 500)` scheduled passes per root; an entry skipped by a reader waits for a later sweep. Retention therefore includes the ten-minute grace, traversal lag, active reader lifetime, scheduler availability, and a new sweep after restart. This is not an aggregate disk capacity limit or a production capacity claim; sustained input beyond traversal capacity requires operational follow-up. Cleanup logs examined entries, removed files/logical bytes, and elapsed time per pass. Pressure-catalog files, leases, warming, stale fallback, scientific identities, and fresh Anvil evidence remain separately owned.

All readers and writers must participate before cleanup is enabled. During rollout from an older binary, stop the old API/worker processes before starting the new worker's cleanup schedule; ordinary overlapping old/new containers do not provide this guarantee. Stop cleanup before rollback to a nonparticipating binary. This code change does not authorize deployment or cleanup of production files.

### Presence ordering and timestamp ties

See [presence ordering and timestamp ties](device-enrollment.md#presence-ordering-and-timestamp-ties) for the shared authority lock, capture precision, compatible retries and conflicting equal-time rejection.

### V4 observation-only presence

See [V4 observation-only presence](device-enrollment.md#v4-observation-only-presence) for capture-scoped UGC evidence, progressive enrichment, and rollout constraints.
