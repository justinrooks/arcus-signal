# Notification delivery and recovery

Signal owns notification delivery until explicit transfer of that responsibility. This specification describes its existing delivery authority, handoff, execution, transport and failure boundaries. [Shared Arcus context](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) defines cross-system ownership. [Alert lifecycle](alert-lifecycle.md), [installation authority](../device-enrollment.md) and [targeting](notification-targeting.md) own upstream state acceptance and discovery. [SPC mesoscale discussions](mesoscale-discussions.md) owns product-specific policy.

## Delivery subject and ledger authority

A notification opportunity has a product-specific identity independent of content rendering, discovery path and execution attempt. NotificationSubject consists of kind, productID and revisionID. Delivery revision is not necessarily content revision.

| Product | Kind | Product ID | Delivery revision |
| --- | --- | --- | --- |
| NWS | nws | Lowercase series UUID | Canonical upstream revision URN |
| SPC meso | spc-meso | SPC-MD-<issueYear>-<number> | initial |

NWS canonical revisions establish independent notification opportunities. A meso discussion has one delivery opportunity per installation, independent of content changes, watch probabilities or polygon refresh. Renotification requires a deliberately approved delivery revision policy.

The generalized ledger identity is (installation UUID, kind, product ID, delivery revision). NWS preserves its existing unique (installation_id, series_id, revision_urn) constraint; non-NWS uses the equivalent subject tuple in a partial unique index. Targeting mode, reason, discovery origin, APNs token and queue execution ID do not create additional entitlements. Only the successful atomic initial insert may proceed; duplicate producers cannot obtain retry ownership.

The four record types share subject vocabulary but not authority:

| Record | Authority |
| --- | --- |
| notification_outbox | Durable dispatch obligation and queue handoff state; includes targeting mode in identity. |
| notification_ledger | Per-installation delivery claim and persisted delivery outcome. |
| notification_debug | Composed preview or candidate copy, diagnostic only. |
| notification_send_attempts | Execution summary, diagnostic only. |

Persistence accepts any nonblank subject kind, ID and revision, with complete explicit tuples and subject_revision_id equal to revision_urn. NWS requires matching series_id and lowercase UUID subject ID; other kinds require null series_id. Whitespace validation is shared across application/SQL constraints. Legacy NWS rows/writers with all three additive fields absent resolve to the original NWS identity. Unknown kinds can round-trip but recognition does not authorize targeting or dispatch. NWS drain and sender remain explicitly NWS-only.

The additive identity migration backfills historical NWS rows and preserves existing foreign keys and deduplication indexes. Its rollback refuses non-NWS data rather than deleting it. The extensible-kind migration changes constraints transactionally across all four tables; rollback to the original allowlist refuses other kinds atomically. Preserve referential integrity and delivery history where migration continuity is required; compatibility columns, dual identities and legacy writers are Signal-specific mechanisms.

## Durable notification dispatch and queue handoff

Canonical alert acceptance or supported coverage acceptance creates applicable durable notification intent in the owning transaction. NWS intent uniqueness is (series_id, revision_urn, mode), not recipient identity. The intent stores reason, dispatch state, attempts, availability, errors and optional target execution correlation, not recipient list or rendered content.

The NWS mode-specific drain selects bounded due ready rows and expired processing rows in availability/ID order using FOR UPDATE SKIP LOCKED. It commits a five-minute processing lease in available_at before contacting Redis. Completion is conditional on row ID, processing state and exact lease (preserving database timestamp precision). A stale owner cannot overwrite a reclaimed lease.

| Handoff outcome | State and recovery |
| --- | --- |
| Successful enqueue and recorded completion | done; increment attempts, clear error. |
| First recorded failure | ready; increment attempts, retain error, 30-second backoff. |
| Second recorded failure | ready; 120-second backoff. |
| Third recorded failure | dead. |
| Abandoned processing lease | Claimable after expiry; abandonment alone does not increment attempts. |
| Enqueue succeeds, completion write fails | Lease remains recoverable; duplicate enqueue possible. |

Handoff is not a distributed transaction with Redis. It tolerates at-least-once enqueue, not guaranteed eventual delivery. Completion means successful enqueue recorded, not consumption. Automatic target acceptance preserves existing handoff state, errors, attempts and deadlines, including exhausted rows. Explicit replay helper can reset dead or delayed/changed ready intents; the UPDATE rechecks state and never resets done or processing (including expired leases). Replay of an existing upstream revision is still the ingestion no-op described by [alert lifecycle](alert-lifecycle.md#identity-and-state-ownership). These are distinct mechanisms, not a blanket instruction to replay.

### Independent NWS handoff recovery

RecoverNWSOutboxScheduledJob runs every 60 seconds independently of acquisition or new revisions. Each tick attempts target, UGC and H3 drains, each bounded to 250 rows. Path errors are logged independently. With a functioning scheduler/worker, available PostgreSQL/Redis, no earlier backlog and bounded execution, a due row gets an opportunity on the next tick, plus drain time. Finite earlier backlog requires additional ticks; sustained arrivals, failed dependencies or unbounded execution prevent any fixed wall-clock SLA. Restart resumes opportunities without resetting leases/backoff. Terminal backlog visibility is separately tracked in [#385](https://github.com/justinrooks/arcus-signal/issues/385).

Target dispatch differs from leased notification dispatch: select/enqueue/update can duplicate a handoff, and dispatched records only queue acceptance. See [target dispatch](../architecture.md#target-dispatch). Presence reconciliation has its [own durable handoff and job retries](notification-targeting.md#durable-reconciliation-intent). Ordinary recovery does not reset done/dead notification intents, replay all lost consumer work or reset delivery claims. Meso has [separately gated handoff and content-change reactivation policy](mesoscale-discussions.md#bidirectional-detection-and-delivery-policy).

## Delivery claim and execution lifecycle

NWS send work validates the typed subject against the series UUID and revision. Load current series/revisions and coverage; recheck the canonical revision after relationship loading to avoid pairing old content with newer coverage. Missing/superseded series stop execution and terminalize owned retrying rows. New/update require active state and known expiry/end strictly in the future (or absent). endedAllClear and cancelInError bypass this active-state check but not canonical subject checks; their presence in the sender is not evidence that cleanup emits these intents.

Initial delivery sequence:

1. Validate subject, revision and lifecycle.
2. Resolve current candidates using the selected mode, capture cutoff and optional installation constraint. Missing/empty H3 coverage stops H3 work; no UGC fallback here.
3. Evaluate freshness/authorization at one reference time for the candidate loop. Fresh/degraded can proceed; stale cannot.
4. Atomically claim the delivery identity. A duplicate claim stops before composition or APNs.
5. Compose candidate-specific notification and best-effort debug snapshot.
6. [Re-read accepted consent and binding](../device-enrollment.md#downstream-consent-enforcement) after claim and before invocation. Denial terminalizes; read failure records retryable consent-eligibility failure. No full geographic re-match occurs here, and in-flight APNs cannot be recalled.
7. Invoke APNs using the candidate's environment and persist outcome. NWS delivery is sequential within the job.

Stale candidates that reach initial freshness evaluation get a missed-decision record rather than consuming a claim, allowing later legitimate discovery. Installations excluded by initial SQL predicates (including hard-stale cutoff) are not individually recorded as missed. Retry ineligibility instead terminalizes the existing retry row. A no-candidate preview is not a recipient or a delivery.

| Ledger status | Meaning |
| --- | --- |
| claimed | Exclusive delivery execution authority; no external success implied. |
| sent | Sender success and completion persisted (not device receipt). |
| retrying | Recorded recoverable failure; only owned retry allowed. |
| failed | Terminal failure. |

These are ordered checks, not one transaction spanning weather state, installation state and APNs. Retry execution reuses the existing ledger row rather than inserting another initial claim.

## Composition and APNs contract

NWS NotificationEngine uses accepted event content and reason. The title uses the first nonblank event, title or headline (fallback Weather Alert); reason distinguishes new, update, ended and cancelled. Body selects event-specific hazard wording; general tone uses severity, urgency and certainty. Preserve distinctions between observed and radar-indicated hazards and between damage categories; do not invent unavailable hazard magnitude.

| Event | Body priority (first available) |
| --- | --- |
| Tornado warning | Catastrophic damage, considerable damage, observed tornado, radar-indicated tornado, generic warning. |
| Severe thunderstorm warning | Tornado possible, destructive winds, considerable damage, wind/hail magnitudes, generic warning. |
| Flash flood warning | Catastrophic flooding, considerable flooding, observed flooding, radar-indicated flooding, generic warning. |

The engine normalizes categorical values, suppresses blank/none/unknown/n/a categories, and supplies mph/in units for magnitude strings without recognized units. Preserve the current copy baseline and test fixtures; changes to hazard interpretation or language are separate product decisions.

For a new warning/watch with a freshness decision, fresh uses "Includes your location" and degraded uses "For your last known area". Other new notifications (and no-candidate previews) use mode-based generic location/area wording. Update, ended and cancellation subtitles are reason-based, not freshness-specific. Current copy does not use stored county/fire-zone labels. Degraded updates retaining generic area wording is a current limitation, not an immutable successor requirement. Stale candidates must not reach new warning/watch composition.

APNsClient sends a visible alert with title, subtitle and body, configured app topic, immediate priority, immediate expiration (no deferred APNs storage), badge 0 and a HotAlertAPNsPayload containing series UUID (arcusAlertId) and canonical revision sent time (revisionSent). Environment routes sandbox to development and prod to production; the NWS sender currently defaults unrecognized stored environment to prod. This default is implementation behavior, not a required successor fallback. Internal critical tone is wording, not Apple's Critical Alerts entitlement. Exact serialization and client consumption remain part of the API/cross-boundary review. Meso-specific resource and copy policy remain with that product.

## Failure classification and conditional deactivation

APNsDeliveryFailureClassifier evaluates invalid endpoint first, then retryable, then terminal:

| Category | Signals | Action |
| --- | --- | --- |
| Invalid token | BadDeviceToken, DeviceTokenNotForTopic, ExpiredToken, Unregistered, HTTP 410 | Terminal failure plus conditional deactivation. |
| Retryable | IdleTimeout, TooManyRequests, InternalServerError, ServiceUnavailable, Shutdown, HTTP 429 or 5xx, non-APNSError transport failures | Mark retrying; preserve installation. |
| Terminal | Other APNSError responses, including payload/provider failures | Fail delivery; preserve installation. |

Use APNs reason code where present, otherwise HTTP status; non-APNSError is TransportError. Unknown transport outcome is not invalid-token evidence. A terminal provider/configuration error does not invalidate an installation.

Invalid-token completion records ledger failure and conditionally updates is_active=false within one database transaction. Compare installation UUID, active state and exact failed token. A delayed failure for token A cannot deactivate a registration holding replacement token B. A thrown operation rolls back both writes. Deactivation preserves identity, credential, consent, presence and ledger history; it is a delivery eligibility change.

Known limitation: the predicate does not compare APNs environment (or distinguish a renewed identical token). An environment-only binding replacement is not protected by this comparison. Preserve the intended protection against stale invalid-endpoint evidence affecting a newer binding, not the exact token-only implementation. This is source-derived, not observed production failure.

## Retry ownership and bounded recovery

Initial claim assigns retry owner and generation zero. The NWS owner is normally the payload deliveryAttemptId; old payloads fall back to queue job ID, then a legacy series/revision/installation-scope key if absent. Preserve exclusive ownership, not legacy fallback identities.

A recorded retryable failure conditionally transitions claimed to retrying using row ID, owner and generation, increments generation and clears completion. After attempt telemetry, a dedicated retryable error triggers the queue's bounded retry policy. Reclaim requires retrying status, exact ledger row, subject, installation, owner and generation. One winner transitions back to claimed at that generation. Concurrent/old attempts cannot reclaim a later generation. Reclaim is not an additional initial claim.

Each retry revalidates current canonical revision, lifecycle, installation eligibility, geographic matching, freshness and post-claim consent/binding. Only previously owned retrying deliveries participate, respecting installation constraints; no new recipients or already sent rows. Ineligible retrying rows become terminal failed with scoped reason (stale revision, lifecycle, candidate or stale location). Reclaim uses current binding rather than a historical token. An owned claimed row is not a retryable row.

NWS queue retries with no owned retrying rows do not perform fresh discovery, including failures before any claim. Meso permits bounded pre-claim discovery recovery while no persisted claim exists for that owner and subject; any persisted claim, including one committed before loss of its database response, closes that boundary. Product-specific pre-claim handling is a documented Signal difference, not a mandate to reproduce NWS's limitation.

Both send jobs configure three retries, with 30/120/300-second delays. Exhaustion terminalizes remaining owned retrying rows with RetryExhausted, scoped by subject, owner and optional installation constraint. It does not reset unresolved claimed rows. Outbox handoff attempts, reconciliation retries and APNs delivery retries are separate budgets.

## Ambiguous outcomes, replay and evidence

APNs invocation and ledger completion are deliberately separate error boundaries. A successful invocation followed by a completion-write failure must not be classified as retryable APNs failure. The row may remain claimed and duplicate discovery cannot reacquire it. This conservative boundary favors avoiding blind duplicates over recovering an uncertain external outcome.

| Failure boundary | Current recovery |
| --- | --- |
| Before durable intent commit | Roll back acceptance transaction. |
| Intent committed, queue unavailable | Pending handoff recovery. |
| Enqueue succeeds, completion write fails | Possible duplicate enqueue after lease recovery. |
| Claim committed, execution lost | May remain unresolved claimed. |
| Retryable failure recorded | Owned bounded retry. |
| APNs succeeds, ledger completion fails | No automatic resend. |
| Completed handoff, consumer work lost | No general consumer-completion replay. |

An ambiguous transport failure can be retried even if APNs accepted the earlier request. Unique initial claim is not exactly-once external delivery. There is no established automatic abandoned-claim repair or eventual device-delivery guarantee. Any successor recovery of unresolved claims requires an explicit ambiguity/duplicate-risk policy, not generic retry. Ledger retention and continuity during migration require separate decisions.

Distinguish evidence: outbox done is recorded queue handoff, claimed is exclusive authority, debug is composed content, sent is recorded successful APNs invocation, attempt summaries describe execution. Neither APNs success nor diagnostic copy proves device receipt, display or user action. Debug and attempt writes are best effort, not ledger authority; failure to write telemetry does not imply failure to deliver. Attempt summary may be absent after a thrown boundary error. Mixed success and retryable failure can report retrying without resending successful recipients.

The first original APNs start timestamp is captured immediately before sender invocation and persisted with the outcome; retry cannot manufacture the original timestamp. Missing start timestamp is not evidence of no APNs call if the outcome write failed. See [primary pipeline latency](../architecture.md#primary-alert-pipeline-latency) for operational timing definitions.

## Successor considerations

Preserve product-specific notification entitlement, durable handoff, exclusive claims and retry ownership, explicit failure classification, binding-aware conditional deactivation, truthful copy and resource contracts, current eligibility and consent rechecks, and explicit ambiguity boundaries. Exact storage schema, SQL leases, queue library, batching, retry intervals, renderer structure and compatibility mechanisms are implementation choices. No new delivery, retention or migration policy is approved here; no Forge implementation or deployment is asserted.

## Implementation and regression evidence

- [Subject identity](../../Sources/App/Models/Notification/NotificationSubject.swift), [identity migration](../../Sources/App/Migrations/AddNotificationSubjectIdentity.swift), [extensibility migration](../../Sources/App/Migrations/MakeNotificationSubjectKindsExtensible.swift), [subject persistence tests](../../Tests/AppTests/NotificationSubjectPersistenceTests.swift): backfill, integrity, unknown-kind isolation, rollback protection.
- [Dispatch store](../../Sources/App/Models/Notification/NotificationDispatchOutboxStore.swift), [DispatchAgent](../../Sources/App/lib/DispatchAgent.swift), [NWS recovery job](../../Sources/App/Jobs/RecoverNWSOutboxScheduledJob.swift), [outbox tests](../../Tests/AppTests/NotificationDispatchOutboxTests.swift): disjoint claims, expired leases, stale completion, no locks across enqueue, retry exhaustion, quiet-weather/acquisition-failure recovery and replay guards.
- [Send job](../../Sources/App/Jobs/NotificationSendJob.swift), [delivery store](../../Sources/App/Models/Notification/NotificationDeliveryStore.swift), [missed decisions tests](../../Tests/AppTests/NotificationMissedDecisionPersistenceTests.swift), [freshness decision tests](../../Tests/AppTests/NotificationSendJobFreshnessDecisionTests.swift): eligibility, initial claim, post-claim enforcement and missed opportunities.
- [NotificationEngine](../../Sources/App/Infrastructure/Notifications/NotificationEngine.swift), [composition tests](../../Tests/AppTests/NotificationEngineTests.swift), [APNsClient](../../Sources/App/Clients/APNsClient.swift): copy, location wording, transport and resource mapping.
- [Failure classifier](../../Sources/App/Infrastructure/Notifications/APNsDeliveryFailureClassifier.swift), [classifier tests](../../Tests/AppTests/APNsDeliveryFailureClassifierTests.swift), [delivery boundary tests](../../Tests/AppTests/NotificationSendJobDeliveryBoundaryTests.swift): classification, atomic invalid-token completion, token rotation, consent read failure, ownership, no recipient expansion, concurrent retry reclaim, scoped exhaustion and mixed outcomes.
- In particular, [sentCompletionFailureDoesNotRetryAPNsDelivery](../../Tests/AppTests/NotificationSendJobDeliveryBoundaryTests.swift#L1442-L1530) injects PostgreSQL sent-completion failure, asserts claimed status with no APNs error or persisted initial start timestamp, repeats delivery and asserts one recording-sender invocation. This characterizes the ambiguous completion boundary, not live APNs receipt.

Tests were inspected, not executed. Source and regression assertions do not independently establish live production behavior. Use isolated issue-scoped PostgreSQL for concurrency/failure-injection tests.
