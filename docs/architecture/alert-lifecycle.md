# NWS alert identity, lifecycle and coverage

This is Signal's canonical NWS ingestion and weather-event specification. It describes existing behavior and recovered decisions, not a Forge implementation plan. [Arcus ecosystem responsibilities](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) establish cross-system ownership; [Signal architecture](../architecture.md) describes the runtime and queue boundaries, and [installation consent and presence](../device-enrollment.md) owns installation authority and geographic observation evidence.

## Identity and state ownership

An NWS message is not the evolving event it describes. Signal separates:

| Concept | Authority |
| --- | --- |
| Series UUID | Arcus-owned event identity across accepted revisions, used by public reads, deep links and delivery. May converge with another series. |
| Revision URN | Unique upstream message identity, the ingestion idempotency key. |
| Current revision URN and sent time | The accepted canonical snapshot and its ordering watermark. |
| Referenced URNs | Upstream relationships used to resolve existing lineage. |
| Content fingerprint | Characterization of content, not an identity or deduplication key. |

`arcus_series` owns the current accepted snapshot: lifecycle, message identity, event timing, severity, urgency, certainty, UGC codes and human-facing attributes. `alert_revisions` preserves unique revision URN, message type, sent/received times, referenced URNs and series association. It is lineage, not a complete immutable archive of every historical payload or a replayable event store. Revision association can change on convergence. `arcus_geolocation` is derived current coverage, not historical coverage per revision.

The mapper prefers the trimmed nonempty properties.id, then feature id, then properties.id as the revision key; feature id remains the source URL. It takes reference identifiers from upstream references. Event name, geographic overlap, VTEC and timestamp similarity are not lineage keys. VTEC is parsed from the first supplied value; the canonical series does not persist the full VTEC or reference payload.

A previously stored revision URN is a complete persistence no-op: no revision, snapshot, lastSeenActive refresh or new dispatch intents. Database uniqueness on revision_urn protects this identity. The pre-insert check alone is not a guarantee of globally serialized ingestion.

## Reference resolution and convergence

Resolve incoming referenced URNs against persisted revisions and collect distinct series UUIDs:

| Resolved series count | Acceptance |
| --- | --- |
| Zero | Create a new series and its first revision; an update with unresolved references can create a separate series. |
| One | Append the unseen revision to that series; separately evaluate snapshot advancement. |
| Multiple | Converge existing lineages, then append and independently evaluate advancement. |

Convergence is deterministic for the resolved candidate set: newest canonical currentRevisionSent wins (missing time ranks as distant past); ties choose the lexicographically smallest UUID string. Ingest acquires the existing candidate series row locks in UUID order before reading current snapshots.

Reassign all losing revisions and undispatched target outbox records to the survivor, rewriting each moved target payload's series UUID. Already dispatched target rows, existing notification outbox rows and delivery ledger rows are not reassigned by this merge routine. Delete losing derived coverage; never borrow it for the survivor. Retain losing series rows, mark them expired, and set lastSeenActive to the merge's asOf time. Tombstones avoid destructive removal of in-flight references, but do not establish redirects or cross-series delivery deduplication.

A non-advancing connecting revision can merge lineages without replacing the surviving canonical snapshot or coverage. Advancing a survivor invalidates its own previous coverage as well. Resolution uses known referenced lineage at ingestion time; it is not a general backfill of unresolved references or proof of global convergence. Preserve continuity and deterministic convergence; exact UUID ranking, tombstone representation and outbox reassignment are Signal mechanisms. Old UUID/deep-link continuity and ledger continuity across migration remain to be explicitly addressed.

## Revision ordering and ingestion acceptance

The live client requests NWS /alerts/active with actual status, land region and the explicit supported-event allowlist in [NwsClient](../../Sources/App/Clients/NwsClient.swift). That list is Signal policy, not all NWS products; do not infer enablement from commented entries. HTTP errors, rate limits, service unavailability and missing response bodies are failures, not empty results.

Require a FeatureCollection envelope with a decodable features array. An empty array is valid; missing/null features or unexpected envelope type fail ingestion. Malformed responses must not renew the successful-sweep watermark, masquerade as empty feeds or cause cleanup of accepted state. Feed health is successful ingestion-run evidence, not lastSeenActive.

For an unseen revision resolved to an existing series:

| Incoming sent | Lineage | Canonical snapshot |
| --- | --- | --- |
| Newer | Append | Advance |
| Equal | Append | Advance |
| Older | Append | Retain |
| Missing | Append | Retain |
| Present with missing current sent | Append | Advance |

New series creation accepts the initial mapped event, including missing sent; revision-row sent falls back to ingestion asOf when missing, but the canonical sent watermark stays optional. A distinct equal-time revision can replace the prior snapshot in processing order. This is implemented behavior, not a verified deliberate tie-breaking rationale. Preserve it as the initial parity baseline unless deliberately changed. Older/missing-time revisions do not initiate new revision dispatch work, although convergence can still reassign existing lineage and pending targets.

Advancing replaces canonical attributes, updates the content fingerprint and lastSeenActive, deletes previous derived coverage and creates applicable new/update dispatch intents. Equal content/geometry does not suppress a distinct advancing revision. The fingerprint is not the acceptance gate.

Upstream sent establishes message chronology. Revision received records the ingestion run asOf timestamp. lastSeenActive records initial/advancing snapshot acceptance and merge tombstoning, not repeated upstream observation. Do not use unchanged lastSeenActive to infer disappearance or feed health.

## Lifecycle and client visibility

Message expiration (expires) and event ending (ends) are distinct; cancellation is revision-driven. Initial mapping uses the earliest available expires/ends: at or before evaluation time it is expired; neither known means active. Message type Cancel maps to cancelled_in_error. When advancing an existing series, a parsed VTEC CAN overrides mapped state to cancelled. Initial creation uses mapped state without that override; do not assume comprehensive VTEC normalization.

| Persisted state | Meaning |
| --- | --- |
| active | Accepted alert state, subject to current validity at read/send time. |
| expired | Time-based expiry or initial terminal mapping; also used for merge tombstones. |
| ended | Declared event end has passed during cleanup. |
| cancelled | Existing-series advancement with VTEC CAN. |
| cancelled_in_error | Cancel message mapping without the advancement override. |

Time-based cleanup changes active to expired when expires <= asOf and ends is absent or >= asOf; then active/expired to ended when ends < asOf. Exact end-time equality is not yet ended by cleanup, but cannot pass active read/send eligibility. Expiration does not require ends. Cleanup does not create terminal notification intents; an accepted later revision may change state. Explicit terminal delivery policies are separate from cleanup.

Geographic collections match UGC or H3 and return active rows only when both known expiry/end times are strictly after evaluation. Terminal rows remain geographically matched and visible within an inclusive one-hour window, measured from expires for expired, ends for ended, and currentRevisionSent for either cancelled state. The corresponding timestamp must be known and no later than evaluation. State and time guards apply together. This supports client reconciliation but does not guarantee recovery after a longer offline period. Derived geometry is not restored merely to display terminal alerts.

V2 targeted UUID lookup returns the current snapshot of any retained series (including terminal/tombstoned), regardless of geographic filters or age; unknown UUID returns 404. A targeted request cannot combine id with location filters. Optional sent is currently ignored, not a historical revision selector. See [API endpoints](../api-endpoints.md) for wire contracts.

Disappearance from the active feed is not cancellation. Terminal state, read visibility and physical retention are independent; the one-hour window is not a deletion rule. [Historical cleanup proposal](../event-cleanup-strategy.md) preserves earlier reasoning, not current authority. A comprehensive pruning policy and evidence that deleted identities cannot be replayed are not established. Preserve lineage and delivery deduplication evidence while work can be replayed; do not infer exactly-once delivery. Lifecycle reconciliation must precede independent retention decisions. Never use a prune operation to decide terminal state, discard still-needed recovery obligations or erase claim evidence while replay remains possible. The historical proposed three/seven/thirty-day windows and destructive SQL are not approved current policy.

## Geographic coverage and targeting modes

The accepted canonical revision owns derived geography. H3 notification matching uses resolution 8 with polygon cell-center inclusion, including holes and deduplicated union of multipolygon cells. This approximates exact point-in-polygon containment: boundary cells may include outside locations or exclude inside locations; small polygons can yield no cells. Signal persists sorted signed Int64 cells, resolution and hashes; its cell hash uses big-endian bit patterns and SHA-256. The library and internal hash/storage format are mechanisms, while interoperable cell identity and coverage semantics matter.

| Geometry / computation outcome | Dispatch policy |
| --- | --- |
| Polygon / MultiPolygon | Write target intent; supported coverage writes H3 notification intent. |
| Nil geometry | Write UGC notification intent directly. |
| Point | Write target intent and UGC intent directly; target processing recognizes unsupported geometry and converges on the existing UGC intent. |
| Polygon cover computation returns coverFailure | UGC fallback; no supported H3 coverage. |
| Supported empty cover | Persist empty coverage and H3 intent; no automatic UGC fallback. |

A thrown processing/persistence error is not automatically a coverFailure. No implicit broad fallback is justified by a successful empty cover. Identical coverage may skip a redundant geolocation update but does not suppress a new canonical revision's notification intent. Re-executing a target for the same revision does not reset existing handoff state automatically.

The geographic read API matches UGC OR H3; [notification matching](notification-targeting.md#candidate-selection-and-geographic-matching) follows the accepted dispatch mode. A polygon alert can be discoverable in a county lookup without authorizing a county-wide push. Until current polygon coverage is accepted, API geometry/H3 and H3 discovery are empty; current UGC read matching remains available, and UGC delivery depends on the selected dispatch mode. Never substitute previous coverage, including after transitions to nil or point.

## Transactional consistency and recovery

Ingest fetches/maps before starting the PostgreSQL transaction. One transaction persists the event batch's lineage, canonical changes, coverage invalidation and applicable target/UGC outbox intents. Late failure rolls back the batch. Queue handoff and time-based cleanup occur after commit; failure in a later phase may mark the ingestion sweep failed without undoing already accepted state. A failed sweep is not proof that no revisions were persisted.

Target computation occurs outside the transaction; accepting supported coverage acquires the same series row lock used during snapshot advancement. Under that lock verify that the payload revision remains canonical, persist derived coverage and H3 notification intent together, and commit before downstream handoff. Do not let stale work restore older geography. Coverage persistence failure rolls back that transaction and fails the job. Revision checking without holding authority through the write leaves a time-of-check/time-of-use race.

Unsupported-point/coverFailure UGC fallback is not covered by the same supported-coverage acceptance transaction: target completion recording and fallback intent creation are separate operations, and delivery depends on downstream canonical revision validation. Do not describe it as atomically accepted coverage. Send jobs recheck the canonical revision after loading coverage to reject mixed-revision reads before claim or APNs. This is not a transaction across external delivery.

The worker attempts target, UGC and H3 outbox handoff independently of incoming data every minute; see [handoff recovery](notification-delivery.md#independent-nws-handoff-recovery) for limits and failure semantics. Durable intent, successful enqueue, consumer completion and successful APNs are distinct evidence. Recovery is an opportunity for pending handoff, not a guarantee of consumer replay or device delivery. Timing telemetry is diagnostic and must not poison committed coverage/intent acceptance.

## Successor considerations

Forge's initial parity baseline is Signal's current endpoint contracts, canonical series and revision semantics, deterministic convergence, time-based validity, terminal lookup visibility, revision-bound derived geography and explicit H3/UGC policy. Preserve acceptance atomicity, durable dispatch obligations, rejection of stale/mixed revision coverage and operational failure distinctions. Batch scope, row locks, storage representation, queue topology and hashing can differ if the guarantees survive.

The precise equal-timestamp NWS policy rationale and dedicated tie/empty-cover regression coverage are not established. Do not silently change behavior while migrating; characterize it or explicitly agree a different policy. Data transfer, preservation of old identities and ledger continuity, retention/pruning and routing/cutover remain separate decisions. No Forge implementation, deployment or ownership transfer is asserted.

## Implementation and regression evidence

- [ArcusEvent](../../Sources/App/Models/NWS/ArcusEvent.swift), [NwsEventDTO](../../Sources/App/Models/NWS/NwsEventDTO.swift), [series](../../Sources/App/Models/NWS/ArcusSeriesModel.swift), [revision lineage](../../Sources/App/Models/NWS/ArcusEventRevisionModel.swift), [revision uniqueness](../../Sources/App/Migrations/CreateAlertRevision.swift), [ingest persistence](../../Sources/App/Services/NWSIngestPersistence.swift): identity, mapping, lineage and canonical acceptance.
- [Ingest job](../../Sources/App/Jobs/IngestNWSAlertsJob.swift), [alert reads](../../Sources/App/Controllers/AlertsController.swift), [target worker](../../Sources/App/Jobs/TargetEventRevisionJob.swift), [H3 coverage builder](../../Sources/App/Jobs/H3CoverageBuilder.swift): lifecycle, visibility, coverage and transaction boundaries.
- [NWSIngestPersistenceFlowTests](../../Tests/AppTests/NWSIngestPersistenceFlowTests.swift): newEventsPersistExpectedTargetingState, duplicateRevisionIsNoOp, revisionOrderingPreservesNewestSnapshot, referencedSeriesMergeReconcilesDatabaseState, olderMergeDoesNotBorrowCoverage, revisionCoverageCoherence (narrow/expand/nil/point), targetAcceptanceSerializesWithIngest (independent transaction contention), sendRejectsMixedRevisionReads (zero claim/send), lateFailureRollsBackCompleteBatch (verify on another connection).
- [NWSInvalidEnvelopeIntegrationTests](../../Tests/AppTests/NWSInvalidEnvelopeIntegrationTests.swift): empty success versus invalid envelopes, retained state and successful-sweep watermark. [NWSAlertLifecycleTests](../../Tests/AppTests/NWSAlertLifecycleTests.swift) and [AlertsControllerTests](../../Tests/AppTests/AlertsControllerTests.swift): expiry without ends, terminal visibility/cancellation windows, targeted lookup and response.
- [H3CoverageBuilderTests](../../Tests/AppTests/H3CoverageBuilderTests.swift), [ingest targeting decisions](../../Tests/AppTests/IngestNWSAlertsJobTargetingDecisionTests.swift), [TargetEventRevisionJobFallbackTests](../../Tests/AppTests/TargetEventRevisionJobFallbackTests.swift): characterized signed cells/hashes, holes, multipolygon union, determinism, point/failure fallback, unchanged-geometry dispatch, repeated target execution and timing failures.

Source and test assertions establish implementation and regression specifications, not newly executed test results or live behavior. Coverage race tests require an isolated issue-scoped PostgreSQL test database. See [agent guidance](../../AGENTS.md) for safe verification.
