# SPC mesoscale discussions

Signal owns its existing SPC meso ingestion, canonical snapshots, coverage and notification delivery. [Shared Arcus context](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) defines cross-system responsibilities. [Installation authority](../device-enrollment.md), [notification targeting](notification-targeting.md) and [notification delivery](notification-delivery.md) own the shared consent, reconciliation, ledger, transport and retry contracts. This document specifies the meso-specific policies, not a Forge implementation or migration plan.

## Product identity and canonical ingestion

An SPC mesoscale discussion is independent of NWS CAP series and revisions. Its canonical product ID is SPC-MD-<issueYear>-<number>, using the actual product issuance year and unpadded discussion number. Numbers are reused annually. RSS pubDate describes feed regeneration, not issuance; it must not change identity. The stored UUID is internal. Persistence enforces unique product key and (issue_year, md_number).

SPCMesoHTTPClient fetches SPC's spcmdrss.xml, requires successful HTTP status and nonempty data, and parses the RSS channel. SPCMesoParser disables external entity resolution, selects SPC MD items and requires a valid HTTP(S) source URL, publication date, description, actual issued time, validity and discussion number (URL first, title fallback). It retains the discussion text, areas, concerning field, numeric/text watch probability and available wind/hail/tornado threat fields. Unknown/unlikely watch probability is not a fabricated numeric probability. Validity and actual issuance parsing must preserve calendar/year rollover and CST/CDT semantics. A valid empty feed is accepted; malformed envelope or selected discussion rejects the feed.

Before persistence, reject invalid validity intervals and conflicting duplicate product IDs within a feed; identical duplicates coalesce. Canonical snapshots are additive across feeds, not a replacement set. There is no separate revision history.

| Observation | Acceptance |
| --- | --- |
| Previously unseen product | Insert snapshot; firstSeen and lastSeen are observation time. |
| Identical fingerprint | Keep content; lastSeen = max(previous, incoming). |
| Changed content, newer observation | Replace snapshot; preserve firstSeen. |
| Changed content, older observation | Ignore, including coverage. |
| Changed content, equal observation | Lexicographically larger fingerprint wins. |
| Product absent from feed | Retain existing snapshot. |

Observation time is sampled at ingest job start, before upstream fetch. Changed content is ordered at PostgreSQL microsecond precision; equal-time comparison deliberately removes lock/writer ordering from the tie decision. SHA-256 content fingerprints and a transaction-scoped SHARE ROW EXCLUSIVE feed-table lock are current implementation mechanisms. The lock serializes first insertion and snapshot/coverage replacement across processes. All accepted products are persisted in one transaction.

Active means validStart <= now < validEnd. Disappearance from a feed does not imply cancellation, deletion or earlier expiration. Physical retention/pruning is a separate policy.

## Geographic coverage and acceptance

SPC text coordinates are decoded from LAT...LON centidegree tokens, including western longitudes encoded without the hundreds digit and all-nine break markers. Absent geometry is permitted; a present malformed block must not silently become a partial polygon. The parser closes a ring with at least three distinct vertices.

SPCMesoCoverage requires a finite, in-range, simple closed single polygon ring, with noncollinear vertices, no zero-length edges or nonadjacent intersections/overlap. It delegates to the shared center-based H3 resolution-8 builder (sorted/deduplicated signed Int64 cells and geometry/coverage hashes). No ring expansion or UGC fallback.

| Accepted geometry | Outcome |
| --- | --- |
| Valid polygon, nonempty cover | Store geometry and completed coverage; eligible for geographic matching. |
| Valid polygon, empty cover | Store completed empty coverage; readable, not geographically targetable. |
| Missing geometry | Keep product readable; delete old geolocation. |
| Invalid or unsupported polygon, or coverage failure | Reject acceptance; roll back entire batch. |
| Unchanged geometry with completed res-8 coverage/hash | Reuse cover without recomputing or rewriting geolocation. |
| Incomplete historical coverage | Recompute on accepted replay. |

Cell-center approximation can include a point outside a polygon sharing an included cell, or exclude a point inside sharing an excluded cell. Tiny valid polygons can cover no cell centers. This differs deliberately from the previous client exact point-in-polygon approach. Current policy is not a claim of exact geometric containment.

Snapshot, coverage and applicable notification intent commit together. Failed generation cannot leave new content paired with old coverage or partially accepted intent. A single SQL read in MesosController joins canonical snapshot and geometry, preserving coherence within the read. Collection reads show active products, optionally matching a valid res-8 H3 cell; unfiltered reads include geometry-free products. ID lookup can return retained inactive products; missing ID is 404. No geometry does not mean invalid product, and readable does not mean targetable.

The owner approved preserving current behavior as the baseline but explicitly left geographic coverage policy open for reconsideration in Forge planning. Resolution, center selection and boundary tradeoffs must not become accidental permanent requirements. Preserve coherent acceptance and explicit handling of missing, empty and failed coverage regardless of future matching policy.

## Bidirectional detection and delivery policy

**Owner-confirmed successor requirement:** event-first and presence-first detection are independently required. A new discussion discovers all eligible installations in its covered area; an installation entering an already active discussion's area discovers that discussion and receives a notification opportunity. Neither path must wait for the other state to change again. Both converge on the same delivery authority, not two independent sends.

With the runtime gate enabled, accepted active products with completed nonempty coverage write an H3/new intent in the same feed transaction. Presence reconciliation queries matching active discussions on meaningful accepted presence transitions and dispatches an installation-constrained MesoNotificationSendJob through the ordinary send lane. The constraint persists through retries. Both paths use the same candidate selection predicates; delivery reloads current eligibility instead of trusting discovery-time recipients.

Meso matching requires an active discussion, completed res-8 coverage with H3 hash, exact cell membership, accepted H3 scheme/resolution 8, active/subscribed/sharing installation, explicit meso preference true, nonempty APNs token and capturedAt within the shared 24-hour cutoff. The send job filters authorization/freshness to fresh/degraded, re-evaluates freshness per candidate and performs the shared post-claim consent and binding recheck. Unknown meso preference, UGC-only presence and stale/denied authorization are ineligible. Gate and loaded validity end are checked again after claim; these are ordered checks, not a transaction encompassing APNs. The send job loads the discussion snapshot separately from the candidate coverage query. Concurrent canonical acceptance can therefore change coverage/content between those reads; unlike NWS, this flow has no equivalent canonical revision-coherence recheck. Atomic ingest and the single-statement public read do not establish a coherent send-time snapshot across these separate reads. Preserve this limitation explicitly; decide successor consistency policy rather than asserting an unimplemented guarantee.

The shared NotificationSubject is kind spc-meso, canonical product ID, delivery revision initial. One atomic initial claim per installation/discussion is enforced by the non-NWS partial unique index. Neither content fingerprint, watch probability, coverage, origin, mode, reason nor repeated presence entry changes identity.

| Change | Dispatch/delivery effect |
| --- | --- |
| First eligible active acceptance | Create intent if absent. |
| Changed accepted content with usable coverage | Reactivate done or dead intent, reset its handoff budget; preserve ready/processing state. |
| Identical replay | May create an absent eligible intent; never reset existing dispatch state. |
| Newly matching installation | May acquire its first claim by either discovery path. |
| Previously claimed installation, content change or re-entry | No additional initial claim. |

Rediscovery is not renotification. Even a failed or unresolved claim retains the initial-claim boundary. Intentional re-notification would require a separate approved delivery-revision policy. See [shared delivery identity and ambiguity boundaries](notification-delivery.md).

MesoNotificationComposer uses accepted county label or "your area", numeric watch issuance chance when available, source text for nonnumeric watch potential (Unlikely retained; unknown/blank becomes unspecified), and available wind/hail/tornado concerns. Explicitly unknown/not expected tornadoes are not included as a concern. Sparse data uses neutral monitoring/open-app copy. Watch issuance probability is not hazard occurrence probability. Fresh and degraded location currently use the same meso wording; this is current behavior, not an immutable future copy requirement. The typed HotAlertAPNsPayload identifies productKind mesoscaleDiscussion and resourceID equal to the canonical product ID, without NWS arcusAlertId. See the [API reference](../api-endpoints.md#apns-weather-product-identity) for current wire compatibility and successor baseline.

## Server ownership and rollout

MESO_NOTIFICATIONS_ENABLED is shared API/worker configuration, disabled by default; only exact true enables. Ingestion and reads remain available when delivery is disabled. The gate controls intent creation, dispatch, presence discovery and send execution, including queued retries. Enabling requires consistent API/worker configuration and valid sandbox and production APNs credential pairs for worker startup, since the API can acknowledge ownership for either environment. Worker owns APNs; the API does not send.

The v3 preference acknowledgment serverOwnsMesoNotificationDelivery is conditional on the gate, explicit accepted meso preference and usable authorized resolution-8 H3 presence for the active/subscribed/sharing installation and nonempty binding. See [installation authority and downstream consent](../device-enrollment.md#downstream-consent-enforcement) for accepted revision and client acknowledgment rules. The value conveys configured responsibility, not live worker health or delivery assurance.

Owner-reported on 2026-11-29: meso notification delivery is enabled and working in production. This does not change the code's default, prove a particular deployed tag/configuration, establish client producer retirement or independently verify end-to-end observations. The existing [deployment and client-retirement gate](../architecture.md#deployment-and-client-retirement-gate) concerns the separate WatchEngine retirement campaign; source/tests alone cannot authorize removal. Preserve coordinated ownership and avoidance of silent gaps or duplicate producers. Whether Forge requires the same rollout scaffolding or acknowledgment contract depends on the explicitly coordinated migration and client baseline.

## Recovery and verification

Scheduled SPC ingest runs every 600 seconds on the ingest lane. The ingest job records best-effort run evidence with fetch, parse_reject, persistence, h3 or notification_handoff failure stage; handoff runs after canonical commit, so handoff failure does not undo acceptance. Ingest scheduling continues independently of meso delivery enablement.

MesoNotificationOutboxStore drains only spc-meso/initial/h3 intents, after ingestion and through minutely recovery while enabled. It uses the [shared handoff contract](notification-delivery.md#durable-notification-dispatch-and-queue-handoff): bounded default 250, five-minute processing lease, exact lease completion, 30/120-second failure backoff and dead at three recorded failures. Database locks are not held across Redis handoff; completion-write failure allows duplicate enqueue after lease expiry. Changed accepted content can reset done/dead only as specified above. No general consumer-completion replay.

Send jobs permit three bounded retries (30/120/300 seconds). Unlike NWS, transient pre-claim failure can rediscover candidates until any owned claim exists for this product; after that, only owned retrying deliveries may participate. This includes a claim committed before a lost database response. Atomic generation-safe reclaim, conditional invalid-token deactivation and ambiguous outcome limitations follow [shared delivery recovery](notification-delivery.md#retry-ownership-and-bounded-recovery). Disabled gate or inactive product at execution terminalizes remaining owned retries; expired/disabled post-claim work fails rather than proceeding to APNs. Installation constraints remain in effect. No exactly-once external delivery or eventual receipt guarantee.

### Controlled synthetic testing

The authenticated development-only POST /v1/dev/notification-test endpoint (also /api alias) uses a separate explicit enablement flag and bearer secret. It validates registration, type meso and valid res-8 H3; creates a short-lived synthetic product through normal canonical acceptance with requested-cell coverage verified. Reserved synthetic products use unmistakable TEST copy. It does not spoof presence or bypass ordinary eligibility or ledger authority.

The requested installationId is a registration check/correlation value, **not a recipient filter**. Ordinary event-first geographic fanout still applies. Isolate database/Redis, use controlled development installations and dedicated authorization; never invoke this procedure against production or TestFlight. See the [development test runbook](../meso-notification-test-runbook.md) for configuration, secrets handling, positive/negative cases, evidence and cleanup.

HTTP 202 returns accepted status, unique productID, installationId, validity end and notificationStatus pending (durable intent accepted) or disabled (gate off). It does not attest to queue handoff, APNs success or device receipt. Verify canonical API read, stored coverage, outbox, candidate/claim/ledger evidence, physical device receipt and exact product navigation separately. A distant negative case verifies no matching delivery within a bounded observation window; it is not a proof of general absence of delivery.

**Deferred successor capability (owner-approved):** retain the testing approach as valuable and eventually extend it beyond mesos to controlled synthetic weather products exercising normal canonical ingestion, geographic targeting/bidirectional detection, consent/eligibility/deduplication, delivery/navigation and failure/recovery verification. Not an initial Forge migration requirement; design remains open. Preserve isolated environments, explicit TEST labeling and dedicated authorization. Do not infer that an endpoint or allocation mechanism has been selected for Forge.

## Successor considerations

Preserve stable annual identity, actual issuance and validity, deterministic atomic snapshot acceptance, coherent coverage, explicit consent and eligibility, bidirectional detection, shared once-per-discussion claim authority and deliberate recovery boundaries. Preserve truthful watch/hazard distinctions and client resource identity. Current H3 policy is open for review; table locking, hashing, queue/storage mechanisms, exact retry delays and transitional rollout mechanisms are implementation decisions. Extension of synthetic testing is deferred. No migration, production verification, Forge implementation or ownership transfer is asserted.

## Implementation and regression evidence

- [SPCMesoClient](../../Sources/App/Clients/SPCMesoClient.swift), [parser](../../Sources/App/Models/SPC/SPCMesoParser.swift), [model](../../Sources/App/Models/SPC/SPCMesoModel.swift), [migration](../../Sources/App/Migrations/CreateSPCMesos.swift), [parser tests](../../Tests/AppTests/SPCMesoParserTests.swift): annual number reuse, issuance versus RSS refresh, timezone/rollover, malformed feeds and optional geometry.
- [Ingest persistence](../../Sources/App/Services/SPCMesoIngestPersistence.swift), [persistence tests](../../Tests/AppTests/SPCMesoPersistenceTests.swift): replay/change/absence/expiry, deterministic conflicts, concurrent canonical acceptance, atomic rollback, geometry replacement/removal and incomplete coverage backfill.
- [Coverage builder](../../Sources/App/Services/SPCMesoCoverage.swift), [coverage tests](../../Tests/AppTests/SPCMesoCoverageTests.swift): center approximation, empty cover, malformed/unsupported polygons; [read controller](../../Sources/App/Controllers/MesosController.swift), [controller tests](../../Tests/AppTests/MesosControllerTests.swift): active/ID and H3 lookup.
- [Matching policy](../../Sources/App/Infrastructure/Notifications/MesoNotificationPolicy.swift), [outbox](../../Sources/App/Models/Notification/MesoNotificationOutboxStore.swift), [send job](../../Sources/App/Jobs/MesoNotificationSendJob.swift), [delivery identity tests](../../Tests/AppTests/MesoDeliveryIdentityTests.swift), [event notification tests](../../Tests/AppTests/MesoEventNotificationTests.swift): event/presence convergence, concurrency, exclusion, repeated moves/content changes, atomic intent, recovery, constrained retry, consent revocation, lease fencing and gate.
- [Composer](../../Sources/App/Infrastructure/Notifications/MesoNotificationComposer.swift), [composer tests](../../Tests/AppTests/MesoNotificationComposerTests.swift): probability, sparse threats, typed resource payload and TEST copy; [APNs readiness tests](../../Tests/AppTests/MesoAPNsConfigurationTests.swift).
- [Ingest job](../../Sources/App/Jobs/IngestSPCMesoJob.swift), [ingest schedule](../../Sources/App/Jobs/DispatchIngestSPCMesoScheduledJob.swift), [ingest job tests](../../Tests/AppTests/SPCMesoIngestJobTests.swift); [test controller](../../Sources/App/Controllers/MesoNotificationTestController.swift), [synthetic service](../../Sources/App/Services/SyntheticMesoService.swift), [synthetic controller tests](../../Tests/AppTests/MesoNotificationTestControllerTests.swift): auth/no mutation, gate off, ordinary fanout, coverage validation, identity allocation and concurrency.

Tests were inspected, not executed; live synthetic or production receipt was not verified in this review.
