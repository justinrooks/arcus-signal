# Arcus Signal Server Architecture

## Purpose

Arcus Signal serves weather intelligence, ingests NWS alerts and SPC mesoscale discussions, manages installation authority and accepted presence, targets eligible installations by H3 or UGC coverage, and sends APNs notifications. This document describes the implemented runtime, persistence boundaries, and delivery guarantees. It is the living architecture reference; [epics-stories.md](epics-stories.md) is historical planning.

## Runtime ownership

- **API (`Run`)** configures HTTP routes and API-scoped Storm Setup/Anvil dependencies. [`configure(_:mode:)`](../Sources/App/configure.swift) calls [`installAPIRequestDependencies(on:)`](../Sources/App/StormSetup/APIDependencyComposition.swift) once for `.api`; this establishes the request graph without starting queue consumers or schedulers.
- **Worker (`RunWorker`)** configures APNs, queue settings, health route, schedules, and queues. [`configure(_:mode:)`](../Sources/App/configure.swift) installs [`WorkerRuntime`](../Sources/App/Worker/WorkerRuntime.swift), whose `startWorkerRuntime(on:)` starts consumers for the configured lanes and the scheduled jobs.
- Both processes share PostgreSQL and Redis/Vapor Queues. The API does not deliver APNs notifications; APNs setup and send execution are worker-owned.

### Queue topology

[`ArcusQueueLane`](../Sources/App/Worker/ArcusQueueLane.swift) defines the `ingest`, `target`, `send`, and `model-artifacts` lanes. Worker configuration applies the same `QUEUE_WORKER_COUNT` to Vapor Queues, with a minimum and default of `1`, through [`configureWorkerQueueSettings(on:)`](../Sources/App/configure.swift). Before any consumer or schedule starts, [`WorkerRuntime`](../Sources/App/Worker/WorkerRuntime.swift) atomically returns abandoned registered model-artifact jobs to waiting while preserving and reporting unknown or malformed entries; failed reconciliation shuts the worker down. After successful reconciliation, `WorkerRuntime` starts consumers for every lane.

See [worker startup and maintenance](operations/deployment-and-recovery.md#worker-startup-and-maintenance) for recovery and operational safeguards.

## Storm Setup and atmospheric evidence

See [Storm Setup](architecture/storm-setup.md) for Signal's orchestration and viability interpretation, the Anvil computation boundary, canonical ingredient authority and evidence acceptance. [HRRR pressure profiles](hrrr-pressure-profile.md) owns acquisition, exact-cycle terrain-aware profile preparation, validated artifact warming and recovery. The API consumes prepared pressure artifacts; worker preparation and cache reclamation remain separate responsibilities.

## AirNow dependency visibility

[Current air quality](architecture/air-quality.md) owns request-driven acquisition, geographic semantics, normalization and caching. See [AirNow dependency visibility](operations/observability.md#airnow-dependency-visibility) for the upstream evidence, health classification and privacy contract.

## SPC mesoscale coverage

See [SPC mesoscale discussions](architecture/mesoscale-discussions.md) for product identity, canonical acceptance, coverage policy, bidirectional discovery, delivery ownership, recovery and controlled synthetic testing. Signal's production meso delivery is owner-reported enabled and working; the gate still defaults disabled.

## NWS alert identity and lifecycle

See [NWS alert identity, lifecycle and coverage](architecture/alert-lifecycle.md) for the canonical series/revision model, reference convergence, ingestion acceptance, lifecycle, client visibility, geographic coverage policy and consistency guarantees. That specification owns NWS weather-event behavior; [notification targeting](architecture/notification-targeting.md) and [delivery](architecture/notification-delivery.md) own discovery and delivery mechanics.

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

See [notification execution and meso metrics](operations/observability.md#notification-execution-and-meso-metrics) for diagnostic telemetry definitions and limitations.

## Primary alert pipeline latency

See [primary alert pipeline latency](operations/observability.md#primary-alert-pipeline-latency) for measurement populations, attribution and completeness rules.

### Persisted stage timing

See [persisted stage timing](operations/observability.md#persisted-stage-timing) for execution correlation and exact stage definitions.

## Guarantees and explicit gaps

- The ledger provides a database-enforced, at-most-one initial claim boundary per installation and delivery subject. NWS uses `(installation_id, series_id, revision_urn)`; meso uses `(installation_id, subject_kind, subject_id, subject_revision_id)` with delivery revision `initial`. See [subject identity and ledger authority](architecture/notification-delivery.md#delivery-subject-and-ledger-authority).
- It does **not** guarantee exactly-once APNs delivery or eventual delivery. A process loss or cancellation after a claim can leave it `claimed`; an unknown APNs outcome cannot safely be inferred from the claim; exhausted or terminally classified rows remain `failed`.
- Bounded APNs retry covers classified transient send outcomes only. General queue replay after consumer failure, abandoned-claim recovery, and a stored-payload redesign remain deferred reliability work. They are not implemented by the outboxes, ledger, Swift concurrency, or `Sendable`.

## Deployment and client-retirement gate

See [deployment and client-retirement gate](operations/deployment-and-recovery.md#deployment-and-client-retirement-gate) for deployed readiness evidence required before removing client producers.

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

See [surface cache reclamation](operations/deployment-and-recovery.md#surface-cache-reclamation) for bounded filesystem maintenance, reader protection and mixed-version rollout safeguards.

## Presence ordering and timestamp ties

See [presence ordering and timestamp ties](device-enrollment.md#presence-ordering-and-timestamp-ties) for the shared authority lock, capture precision, compatible retries and conflicting equal-time rejection.

## V4 observation-only presence

See [V4 observation-only presence](device-enrollment.md#v4-observation-only-presence) for capture-scoped UGC evidence, progressive enrichment, and rollout constraints.
