# Notification targeting and location reconciliation

This Signal-owned specification connects [accepted installation consent and presence](../device-enrollment.md) with [canonical NWS alert lifecycle and coverage](alert-lifecycle.md). The [Arcus ecosystem](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) establishes cross-system responsibilities. This document owns discovery and reconciliation, not upstream weather acceptance or the delivery ledger implementation. Meso-specific policy remains in [Signal architecture](../architecture.md#spc-mesoscale-coverage).

## Candidate selection and geographic matching

Discovery is not delivery authorization. NWS event-driven candidate queries join accepted installation and presence state, requiring active, subscribed, sharing enabled, a nonempty stored APNs token and captured_at at or after the hard-stale cutoff (inclusive). Current authorization and freshness classification are applied before claiming, and [post-claim consent enforcement](../device-enrollment.md#downstream-consent-enforcement) remains required. SQL exclusions are not APNs failures.

| Target mode | Geographic requirement |
| --- | --- |
| H3 | Current presence scheme h3, resolution 8, nonnull cell in the product's accepted H3 coverage. Empty coverage matches nobody. |
| UGC | County OR forecast zone OR fire zone matches an accepted product UGC code; H3 scheme/resolution are not required. |

UGC matching uses stored codes, not display labels. A retained H3 column under ugc-only scheme is not valid H3 evidence. Failed H3 matching or missing/empty H3 coverage does not authorize UGC fallback; dispatch mode follows the [product coverage policy](alert-lifecycle.md#geographic-coverage-and-targeting-modes). API geographic read matching is a separate contract.

Event-driven discovery finds installations for a canonical alert revision; presence-driven discovery finds active canonical alerts for one installation. Geographic predicates must agree, but prefilters are not identical: the reconciliation worker first evaluates general presence usability, then discovers active matches; the send candidate queries apply the capture-time cutoff and the send job applies freshness. Never equate either discovery result with final authorization.

An optional installation UUID constraint narrows both send candidate queries. It is not a bypass of matching, consent, freshness or lifecycle checks. If a location-driven installation moves out before candidate resolution, it no longer matches. Current-state reads are not a guarantee against every concurrent change before external send.

## Presence reconciliation triggers

The API compares previously persisted state and the accepted authoritative result under installation authority. Both are evaluated using the same request reference time. First usable presence, regained usability, or changed targeting fingerprint while usable creates a reconciliation obligation. This closes the event-only gap: an installation can enter an already warned area without another upstream revision.

| Previous state | Accepted current state | Trigger |
| --- | --- | --- |
| Absent | Usable | firstUsablePresence |
| Unusable | Usable | becameUsable |
| Usable | Usable, changed fingerprint | movedWhileUsable |
| Usable | Usable, unchanged fingerprint | None |
| Any | Unusable | None |

General usability requires active installation, subscription AND sharing, nonblank APNs token (trimmed), at least one nonnull targeting field, and fresh or degraded status under the shared [location freshness policy](../device-enrollment.md#location-freshness-and-eligibility). Regaining usability can follow fresh capture after hard staleness, renewed subscription or a restored delivery binding. Revocation/restoration fencing still requires new geographic evidence where applicable. An absent presence cannot trigger preference-only discovery.

The fingerprint consists of H3 cell, county, forecast zone and fire zone. Movement includes changes in available evidence (such as same-capture UGC enrichment), not merely physical movement. Source, capture time, labels and client metadata are not independent fingerprint inputs. Unchanged usable heartbeats do not create work; rejected stale/ignored observations and stale/conflicting consent do not create intent. Equal accepted consent can restore usability by refreshing independent binding/metadata.

Known limitation: the fingerprint includes stored H3 cell regardless of scheme, and omits scheme and resolution. General usability is less restrictive than actual product matching. A scheme-only or resolution-only correction with otherwise unchanged usable fingerprint can miss a discovery opportunity. Actual matching still enforces the proper scheme and resolution. This is a source-derived limitation, not a production incident; preserve meaningful eligibility-transition semantics rather than reproduce this omission.

## Durable reconciliation intent

Accept authoritative state and insert the reconciliation obligation in the same PostgreSQL transaction. An insertion failure rolls back the owning mutation. The immutable intent identity is (installation UUID, accepted presence capture timestamp, trigger category, SHA-256 targeting fingerprint). Database uniqueness and ON CONFLICT DO NOTHING absorb identical insertions. The fingerprint hash is a mechanism, not a delivery identity.

After commit, the API awaits a best-effort target-lane enqueue and handoff bookkeeping, not reconciliation completion or APNs. Handoff failure does not undo the accepted mutation or turn its acknowledgment into a delivery result. The ready intent remains recoverable. A failed bookkeeping write can leave an already enqueued intent ready; concurrent API and scheduled handoffs can also duplicate enqueue because ready selection is not leased.

The scheduled drain selects at most 100 due ready intents, ordered by availability, creation and UUID. Handoff success conditionally marks only a ready row done, increments attempts and clears last error. Failure conditionally increments attempts, stores bounded error-type evidence and advances availability with delays 60, 300, 900, then 3600 seconds capped. The ordinary handoff path has no fixed attempt exhaustion; a dead state exists but is not automatically reached by those failures. A done/dead row cannot be overwritten by normal ready-row completion. Concurrent handoffs are not serialized by attempt generation.

A done intent means successful queue enqueue, not successful reconciliation or delivery. The reconciliation job itself has three queue retries at 15, 60 and 300 seconds; exhaustion is logged. These retry boundaries are distinct from notification queue handoff and APNs retries. No automatic consumer-completion replay is implied by outbox done.

## Active-alert discovery and constrained dispatch

The reconciliation payload identifies intent, installation and trigger category, not historical recipient geography. At execution, reload authoritative installation and presence; missing/unusable state is a no-op. Discover NWS matches from current presence and canonical series/revision joined to existing notification dispatch intent, requiring:

- active series with known expires and ends strictly after evaluation (or absent);
- canonical revision lineage row and matching current-revision notification outbox row;
- H3 or UGC mode and new or update reason;
- active, subscribed, sharing installation with nonempty token and matching current geography.

Discovery does not require outbox handoff state done; existing durable mode/reason is provenance, not proof of delivery. The worker's usability read and matching query are distinct reads, not a frozen snapshot. It enqueues the ordinary NotificationSendJob on the send lane for each match, constrained to the triggering installation and recording presenceReconciliation origin. The existing send path revalidates revision, lifecycle policy, matching and freshness. It owns claim, candidate-specific copy, APNs environment, completion and telemetry; reconciliation never sends directly.

Reconciliation can discover already active alerts when geography becomes available, but not ended/expired or superseded alerts as historical catch-up. A partial enqueue failure can retry discovery and enqueue duplicates. The installation constraint remains in force through retries; retry eligibility is rediscovered for owned retrying deliveries, not unrestricted fanout. Meso discovery is separately gated and uses the ordinary constrained meso sender; product-specific rules belong to the meso specification.

## Discovery and delivery convergence

All NWS discovery paths converge on one atomic initial delivery claim per (installation UUID, series UUID, revision URN). Mode, reason and origin are recorded but are not identity dimensions. Database uniqueness, rather than producer coordination, prevents duplicate initial claims.

| Scenario | Expected behavior |
| --- | --- |
| Enter existing alert area | Eligible for initial claim if all send gates pass. |
| Leave | No current matching delivery. |
| Re-enter same revision | May rediscover/enqueue; existing claim prevents another initial claim. |
| New canonical revision | Independent claim opportunity. |
| Concurrent event and presence discovery | One initial claim for the shared installation/revision; other eligible installations remain independently eligible. |
| Duplicate handoff or reconciliation execution | Repeated discovery converges on the same claim. |

A reconciliation intent is not a new notification entitlement. An existing initial claim does not establish success, and duplicate producers do not acquire retry ownership. The claim guarantee is not exactly-once APNs delivery. [Delivery mechanics](../architecture.md#candidate-selection-claim-and-apns-delivery) own retry state, ambiguity and external outcomes.

## Successor considerations

Preserve shared geographic matching semantics, meaningful eligibility transitions, atomic reconciliation obligation, recoverable handoff, current-state discovery, product-mode provenance, installation-scoped execution and discovery-independent delivery identity. Do not prescribe the SQL, outbox identity representation, queue topology, batch size or retry schedule for Forge. Preserve the operational distinction between handoff and consumer completion. The current fingerprint limitation is not a required successor defect. Ledger continuity and migration ownership remain explicit decisions; no transfer or deployment is asserted.

## Implementation and regression evidence

- [Candidate queries](../../Sources/App/Models/Notification/NotificationCandidateStore.swift), [candidate query tests](../../Tests/AppTests/NotificationSendJobCandidateQueryTests.swift): hard cutoff, installation exclusions, UGC code families, empty H3 coverage, constrained matches and movement.
- [Trigger policy](../../Sources/App/Infrastructure/Notifications/PresenceReconciliationTrigger.swift), [trigger tests](../../Tests/AppTests/PresenceReconciliationTriggerTests.swift), [shared intent seam](../../Sources/App/Controllers/DevicePresenceSnapshot.swift), [v3/v4 controller](../../Sources/App/Controllers/DeviceControllerV3.swift): meaningful transition, unchanged heartbeat, denied/targetless state and authoritative acceptance.
- [Outbox migration](../../Sources/App/Migrations/CreatePresenceReconciliationOutbox.swift), [outbox store](../../Sources/App/Models/Notification/PresenceReconciliationOutboxStore.swift), [outbox tests](../../Tests/AppTests/PresenceReconciliationOutboxTests.swift): transaction participation, uniqueness, ordered readiness, retry metadata and terminal-state guards.
- [Scheduled drain](../../Sources/App/Jobs/DispatchPresenceReconciliationScheduledJob.swift), [reconciliation job and handoff](../../Sources/App/Jobs/ReconcileInstallationAlertsJob.swift), [delivery claim](../../Sources/App/Models/Notification/NotificationDeliveryStore.swift): durable handoff, current-state discovery and shared claim.
- [LocationDrivenAlertReconciliationFlowTests](../../Tests/AppTests/LocationDrivenAlertReconciliationFlowTests.swift): entryReentryAndNewRevision, authoritativePresenceTransitions, nwsH3MatchingRequiresCurrentSupportedPresence, active/revision filtering, concurrentDiscoveryConvergesOnOneClaim (two installations, gated concurrent sends and actual claim contention), duplicateDrainAndRetry. Older flow fixtures exercise the v1 compatibility path; [DeviceV3ControllerTests](../../Tests/AppTests/DeviceV3ControllerTests.swift) characterizes current consent and presence acceptance, not a requirement to retain v1.

These source and regression assertions are not newly executed tests, live queue/APNs observations or proof of complete recovery. Historical planning records remain supporting evidence until disposition review.
