# Installation identity, enrollment and authenticated device writes

This document owns Signal's installation identity, authority, accepted consent and geographic presence contracts. For targeting and delivery mechanics, see [architecture](architecture.md). The successor planning notes below distinguish durable guarantees from Signal's temporary rollout mechanisms.

## Installation identity and state ownership

The stable client-supplied installation UUID is the accountless identity for application state and notification continuity. It is not proof of caller authority, a person identifier, or an APNs token.

- SkyAware owns generation and persistence of the installation identity and credential. Signal owns the accepted credential binding and accepted server state for that UUID.
- The credential establishes caller authority independently of delivery registration. Enrollment is available without notification permission or an APNs token; it creates no delivery state, presence, activity facts, reconciliation intents or ledger entries and does not modify existing ones.
- The mutable APNs token and environment identify the delivery destination, not the installation. Authorized binding changes must not create a new installation or reset its notification history or consent merely because the token changed.
- Consent and presence are separately accepted state associated with the same UUID. Authority is necessary but does not override the applicable consent and location acceptance rules.
- Foreground activity is independent of notification registration and eligibility. Signal records at most one activity fact per installation per UTC receipt date. Later API versions impose their own initialization prerequisites.

Signal implements these boundaries through UUID-keyed installation and credential records, separate presence and daily activity records, and an installation-associated notification ledger. These physical storage choices are not a requirement for a successor. Client identity lifetime across uninstall, reinstall and restoration is not established by Signal's server contract.

## Enrollment contract

The original owner-approved enrollment contract is [Signal #377](https://github.com/justinrooks/arcus-signal/issues/377) and [ArcusCore #10](https://github.com/justinrooks/ArcusCore/issues/10). [Signal #386](https://github.com/justinrooks/arcus-signal/issues/386) originally adopted ArcusCore 0.6.0, revision `d648e2c91c687511daf9a1f7cecaf9c52b283713`, and its `InstallationEnrollmentRequest` and `InstallationEnrollmentAcceptedResponse`. Client integration belongs to [SkyAware #796](https://github.com/justinrooks/project-arcus/issues/796); consent ordering is independently tracked in [Signal #379](https://github.com/justinrooks/arcus-signal/issues/379).

Use HTTPS for all enrollment and device writes. The deployment's TLS terminator owns HTTPS enforcement; do not expose the internal HTTP listener directly to clients. Never persist, echo or log the raw credential on the server. Neither credentials nor Authorization headers may be included in proxy/application request-body or header logging.

`POST /v2/devices/enroll` (also `/api/v2/devices/enroll`) accepts `installationId` (UUID string) and `credential` (canonical base64url encoding of 32 cryptographically random bytes). The 43-character unpadded encoding and its single trailing `=` padding bind the same decoded credential.

SkyAware generates and persists the credential in Keychain before its first request and tracks successful enrollment separately from secret generation. If the acknowledgment is lost, retry using the same credential, not a new secret. This makes retries safe even when the first server transaction committed before the connection failed.

| Condition | Response | Effect |
| --- | --- | --- |
| New UUID or first eligible unclaimed legacy UUID | 200, `{"status":"accepted"}` | Establish credential binding without changing other state. |
| Same UUID and same decoded credential | 200, `{"status":"accepted"}` | Existing binding unchanged. |
| Claimed UUID with a different credential | 409 | No replacement. |
| Malformed enrollment | 400 | No authority created. |
| Persistence failure (tested database insertion failure) | 500 | Transaction rolls back; same-credential retry can succeed later. |

Acceptance confirms the binding exists, not notification registration, consent, presence, or delivery eligibility. Credential rotation and recovery are deliberately deferred; enrollment must not become a reset path.

Signal stores only a SHA-256 verifier (hex digest of decoded bytes), compared using secure comparison. A cryptographically random 256-bit credential is not a human-generated password. Verifier-only persistence avoids storing the raw bearer secret without introducing a password, account, session or refresh-token infrastructure. The additive `CreateInstallationCredentials` migration creates `installation_credentials` with a unique UUID key and no device-installation foreign key, so token-free enrollment does not invent delivery state.

## Authorization and serialization

Every protected device mutation requires exactly one Authorization header with a bearer credential matching the installation UUID in the payload. Missing, malformed, wrong-owner or unregistered credentials return 401 for otherwise valid protected requests. Credentials are not embedded in mutation payloads.

| Version | Device mutation routes | Authority and acceptance prerequisites |
| --- | --- | --- |
| v1 | preferences, location-snapshots, foreground-activity | Legacy writes enabled and UUID unclaimed. A claimed UUID returns 401 even with a bearer credential. |
| v2 | preferences, location-snapshots, foreground-activity | Valid credential; no accepted v3 consent revision. Otherwise authenticated but promoted installations return 409. |
| v3 | preferences, location-snapshots, foreground-activity | Valid credential. Location and activity require initial accepted v3 consent (409 if absent). |
| v4 | location-snapshots | Same credential and initial consent requirements as v3; updated location acceptance behavior. |

Both unprefixed and `/api` roots enforce the same rules. Successful foreground activity returns 204. Enrollment remains v2; ordinary re-enrollment with the same credential does not reset the consent version floor.

Enrollment and all client device mutations acquire the same transaction-scoped PostgreSQL advisory lock derived from the canonical UUID. The verifier, consent and relevant mutable state are read and the mutation performed on the same transaction connection while holding the lock. This protects UUIDs without existing rows and coordinates separate API processes. Rejected authority attempts cannot alter installation metadata, presence, daily activity or reconciliation intents or cause downstream handoff. Accepted reconciliation handoff occurs after commit.

A legacy mutation that wins the lock may commit before enrollment; if enrollment wins, the legacy mutation must observe the claim and fail. Two competing first claims using different credentials have exactly one winner. Authorization outside the mutation transaction was rejected because a legacy write could pass admission and commit after a claim. A delivery-row lock alone cannot protect a UUID before a row exists, and an in-process mutex cannot coordinate separate processes. Preserve the atomic logical installation boundary, not necessarily the advisory-lock mechanism.

## Legacy compatibility and retirement

Legacy `/v1/devices/...` and `/api/v1/devices/...` mutations are accepted only for unclaimed UUIDs while `DEVICE_LEGACY_WRITES_ENABLED=true` (default). `false` disables all legacy mutations while retaining enrollment and authenticated routes. Other values fail API startup. Startup logs identify the selected compatibility state. The setting is read from the API process environment; an operator using Compose must pass it into that container explicitly.

The approved temporary first claim of an existing unclaimed UUID uses possession of that UUID alone, without cryptographic proof of historical ownership or APNs matching. The original decision accepted bounded trust-on-first-use risk to maintain notification continuity without APNs-token verification, attestation, accounts or generalized identity recovery. A claimed UUID cannot be overwritten with a different secret. This compatibility mechanism is not a permanent security guarantee.

[Signal #387](https://github.com/justinrooks/arcus-signal/issues/387) owns the separately approved retirement work. Review authenticated client adoption, old-client impact, notification and opt-out continuity, treatment of remaining unclaimed installations and rollback constraints before retirement. Preserve installation and notification history; do not remove unrelated v1 weather APIs. The rolling 180-day active cohort is reporting evidence, not an authorization expiration rule or automatic removal deadline. Disabling legacy writes alone does not remove the existing legacy first-claim behavior. No retirement date or production setting is implied.

## Deployment and recovery

The original staged rollout required Core 0.6.0 publication, then compatible Signal, then the Keychain-persisting SkyAware client. Apply the additive migration before serving the authenticated API; retain legacy compatibility during the initial overlap. Replace/drain all old API processes before clients begin enrolling: old binaries do not enforce the credential boundary. Verify enrollment/retry, protected writes, alias parity and rejection of v1 writes after claim in a non-production environment. Observe the overlap before separately authorizing retirement. This describes the rollout contract, not current deployment evidence.

After any credential is claimed, rolling back to a binary that predates authority enforcement reopens unauthenticated writes. Recover by rolling forward or keeping device writes unavailable until a compatible binary is restored. Preserve credential records across ordinary releases and backups; do not erase verifiers or revert the credential migration as routine rollback.

Signal enforces migration reversal safety: the emptiness check and schema deletion execute under one PostgreSQL ACCESS EXCLUSIVE table lock and transaction. Empty-table reversal is available before enrollment; populated reversal is refused without losing authority. Unconditional reversal and an unlocked emptiness check were rejected because they can erase accepted claims, including claims concurrent with rollback.

A successor migration or backup restore must account for already acknowledged bindings. Restoring an earlier snapshot may lose accepted authority; this is a migration/recovery risk, not an existing automated restore safeguard. Recovery must preserve the security commitments made to clients or keep affected writes unavailable until a safe recovery is established.

## Accepted consent

SkyAware owns current user intent and observed OS authorization; Signal owns the accepted server-side snapshot and enforces it. Authentication proves caller authority, not the ordering of that caller's intent. Before v3, both preferences and location uploads could overwrite consent, allowing delayed authenticated requests to restore superseded permissions. Client pre-send checks cannot recall in-flight HTTP. [Signal #379](https://github.com/justinrooks/arcus-signal/issues/379) therefore separates consent from geographic presence and establishes monotonic acceptance. Signal originally adopted ArcusCore 0.7.0 for the v3 contracts.

The complete consent snapshot contains exactly four required fields:

| Field | Meaning |
| --- | --- |
| `isSubscribed` | Notification subscription. |
| `mesoNotificationsEnabled` | Explicit meso notification preference. |
| `locationSharingEnabled` | Permission to share location with the backend. |
| `locationAuthorization` | Reported Core Location authorization: always, whenInUse, denied, restricted, notDetermined or unknown; not iOS notification permission. |

Only preferences write consent and APNs binding. Location writes observation evidence, ordered by capture time, never consent or binding; activity writes only the daily activity fact. Preference acceptance may invalidate geography as a privacy enforcement action. APNs tokens, client metadata, geographic freshness and activity are not consent revision inputs. Consent is necessary but insufficient for delivery eligibility.

### Consent revisions and acknowledgment

The approved client contract ([SkyAware #798](https://github.com/justinrooks/project-arcus/issues/798)) requires one durable installation-scoped revision authority tied to the installation UUID, starting at 1 with a positive signed 64-bit integer. Increment only when the four-field snapshot changes; persist the snapshot and revision together before sending. Retries, restarts, token/metadata changes and location uploads do not independently increment it. Fail closed on overflow or loss/corruption of previously established revision state; never relabel old queued consent with a new revision. Existing user settings remain the source of user intent; the persisted revision snapshot is ordering evidence, not another settings authority. These are approved client obligations, not independently verified client implementation in this document.

`POST /v3/devices/preferences` and its Signal `/api` alias compare consent atomically under installation authority. The server accepts any valid first or higher revision; contiguous numbering is not required.

| Incoming revision | HTTP / status | Effect |
| --- | --- | --- |
| First or higher | 200 accepted | Replace the complete snapshot and revision. |
| Equal, identical four-field snapshot | 200 unchanged | Preserve consent; may refresh delivery binding, metadata and reconciliation eligibility. |
| Equal, conflicting snapshot | 409 | No mutation. |
| Lower | 200 stale | No mutation, including binding, metadata, presence and reconciliation; return current accepted revision and ownership. |

Malformed fields return 400; invalid authority returns 401 for otherwise valid protected requests. The response contains `status`, `acceptedConsentRevision`, `receivedAt` (ISO-8601 UTC) and `serverOwnsMesoNotificationDelivery` (Boolean). Clients must compare the acknowledgment and status with their current durable local revision before applying side effects; an HTTP 200 is not proof the submitted snapshot was applied. Stale responses must not overwrite current local ownership.

Omitted/null `apnsDeviceToken` preserves both token and environment; a nonempty supplied token updates both, and empty/whitespace token is invalid. Environment is required even when the token is omitted. Required platform/version metadata is independent of consent equality. Tokenless initialization stores an empty binding (excluded from targeting). Consent revisions do not order APNs token freshness independently.

Signal stores nullable `consent_revision` and `location_sharing_enabled` (true default/backfill for unversioned rows). The first accepted v3 consent atomically establishes the permanent protocol floor; failed attempts do not promote. V1/v2 mutations then fail even with valid bearer authority, while v2 enrollment remains available. V3 activity and v3/v4 location require initial accepted v3 consent (409 if absent). The migration refuses reversal with any promoted installation under an exclusive table lock. Do not roll back to a binary unaware of the floor. The compatibility floor is Signal's transitional mechanism; the invariant is that no unversioned writer can bypass revisioned consent.

## Location evidence revocation and restoration

Effective location permission requires both accepted sharing and granted Core Location authorization (always or whenInUse). On an accepted transition into or out of effective permission, or initially disallowed consent with no fence, Signal persists `location_evidence_not_before` as the maximum of the previous fence, current server time sampled after acquiring installation authority, and previously accepted capture time (including permitted future skew).

Clear H3 identity/resolution, county, forecast-zone, fire-zone and geographic labels; set the scheme to ugc-only while preserving capture watermark and other observation metadata. A location observation is ignored while permission is disallowed. After restoration, observations at or before the fence are stale; only strictly newer evidence can restore geography, subject to other acceptance rules. Neither outcome creates presence or reconciliation mutations. Restoration is not reuse of old geography.

Ordinary subscription, meso preference, APNs binding, granted-to-granted authorization changes and identical consent retries do not advance the fence solely because of those changes. Subscription-only opt-out suppresses delivery but retains geography. The fence also excludes previously loaded candidates after claim even when permission has subsequently been restored.

Rejected alternatives: checking current consent/freshness alone revives old geography after restoration; clearing geography alone allows replay; deleting presence loses the capture watermark; server-time-only fences miss accepted future-skewed captures; sampling time before the lock can precede the transition actually observed. Signal cannot reconstruct unobserved consent history.

The additive fence migration backfills currently revoked promoted installations and clears their geography, preserving legacy geography. It uses PostgreSQL clock_timestamp() after the DDL lock wait, not transaction-start now(), and includes the prior accepted capture. Reversal refuses any populated fence under an exclusive table lock. Preserve the boundary in both API and worker binaries; do not roll back to binaries unaware of it.

## Geographic presence

### Presence ordering and timestamp ties

V3/V4 location writes authorize and compare capture times under the same installation transaction lock, including first presence creation. Location uses the capture timestamp, not a location revision, and never writes consent, binding or client metadata. Valid observations return 200 with `status: accepted | stale | ignored` and ISO-8601 `receivedAt`; stale/ignored are not successful persistence. Capture timestamps more than five minutes ahead of request-time server time are rejected. Shared payload validation requires paired H3 fields for H3 scheme; incomplete required H3 fields fail without refreshing old presence.

V1–V3 retain legacy equal-time acceptance-order and patch semantics. V4 compares at PostgreSQL microsecond storage precision (ingress truncation and recovery of persisted tick). Strictly older captures return stale with no mutation or reconciliation. Equal captures with conflicting scheme, supplied H3 identity/resolution or already accepted UGC code return stale. Compatible equal captures can refresh receipt metadata and fill missing enrichment, preserving omitted fields; unchanged targeting creates no extra intent. Labels are enrichment metadata. When capture chronology cannot be distinguished, first accepted geography wins. Clients should preserve fractional seconds; both fractional and whole-second ISO-8601 captures are accepted. This protects whole-second collisions and sub-database-precision ties.

### V4 observation-only presence

`POST /v4/devices/location-snapshots` (and Signal's `/api` alias) uses the v3 location payload and acknowledgment, existing enrollment credential, installation lock and initialized v3 consent. V4 is the current observation contract.

UGC codes and labels belong to the accepted capture, not its H3 cell. Every strictly newer V4 capture, even within the same H3 cell, or accepted change of scheme/supplied H3 identity/resolution clears previous UGC codes and labels before applying supplied enrichment. Omitted enrichment is unknown for the new capture. Compatible same-capture retries can fill missing codes and preserve omitted fields. Changing a county or fire-zone code clears its old label before applying a supplied label. Older or conflicting equal captures cannot revive old geography.

An installation may cross a UGC boundary inside an unchanged H3 cell. Retaining prior enrichment would make incorrect geography appear fresh. Independent H3-only capture followed by same-capture enrichment provides immediate H3 matching; UGC-only and unsupported-geometry alerts must wait for current enrichment. When enrichment changes usable targeting, durable reconciliation discovers still-active alerts even if they predate enrichment. Identical compatible retries do not duplicate intents; alerts ending/expiring before enrichment are not recovered by active-alert reconciliation. This is a correctness-over-coverage choice, not a guarantee of notification delivery.

Signal may retain H3 columns when accepting a newer ugc-only capture, but H3 matching requires the h3 scheme, resolution 8 and a cell match. This storage artifact need not be reproduced. No geocoder, NWS lookup, new DTO or schema migration was needed for V4's capture-scoped semantics.

Historical deployment constraints: deploy compatible Signal before SkyAware v3 (verify old routes then new isolated v3 behavior); enable SkyAware 1.5 independent H3-only presence explicitly with V4 and authenticated payload/acknowledgment validation, never fallback to V3. Signal #406 ordering coverage includes V4. Deploy Signal #412 to every API instance before SkyAware #874 fractional timestamp correction, and Signal #414 to every API instance before SkyAware LOC-16 (#878) capture-scoped enrichment release. Do not roll back the ordering safeguard while V4 writers rely on it. These are release sequencing requirements, not evidence of deployment or physical-device/APNs behavior. Global legacy retirement remains separate.

## Location freshness and eligibility

Age is max(0, evaluation time minus capturedAt), not receipt time, last-seen time, client-reported age, or preference sync time. Replaying the same observation cannot extend freshness. Use the shared policy in reconciliation and notification delivery:

| Authorization | Fresh | Degraded | Stale |
| --- | --- | --- | --- |
| Always | 0–6h inclusive | >6h through 24h inclusive | >24h |
| When In Use | 0–2h inclusive | >2h through 24h inclusive | >24h |
| Denied, restricted, notDetermined, unknown | Never | Never | Always |

Fresh and degraded may proceed; stale does not authorize delivery. The model balances continued warning coverage against declining geographic confidence; exact original empirical calibration of the thresholds is not established. Preserve current thresholds as the initial Forge policy baseline; deliberate future policy changes require evidence.

Freshness alone is not eligibility. Active/subscribed/sharing installations require a nonempty APNs binding, applicable geographic evidence, matching product, and product-specific consent/gates/lifecycle. Reconciliation uses the shared usability/freshness policy before discovering active matches. Actual H3 matching requires scheme h3 and resolution 8. Reconciliation's fingerprint tracks H3 cell and UGC codes; detailed trigger and discovery guarantees belong to the [targeting specification](architecture/notification-targeting.md).

## Downstream consent enforcement

Location admission, current-state reconciliation, candidate matching/freshness evaluation, ledger claim and post-claim consent checks are distinct. The ledger establishes an exclusive delivery claim, not unconditional permission to send. NWS and meso send jobs re-read accepted consent after initial and retry claims, before APNs invocation. Missing installations fail closed, including legacy. For promoted installations the recheck requires active/subscribed/sharing, granted location authorization, candidate capture strictly after any fence, exact current nonempty token and environment, and explicit meso preference for meso delivery. It is not a full second geographic matching operation. Signal's unpromoted legacy exception returns true for an existing installation; it is not a successor requirement.

Denied eligibility completes the claim as failed without sending (ConsentRevokedBeforeSend). A failed eligibility read marks the claim retryable (ConsentEligibilityReadFailed), without sending; bounded retry and completion ownership are detailed in [architecture](architecture.md). Freshness exclusions precede initial delivery claims; NWS stale candidates that reach the decision boundary can record a missed decision, not an APNs failure. No database transaction spans APNs; already started requests cannot be recalled. This does not guarantee that every concurrent change between the last check and invocation is observed.

For v3 preference responses, `serverOwnsMesoNotificationDelivery` is computed from the runtime rollout gate, accepted explicit meso preference, active/subscribed/sharing installation, granted authorization, nonempty binding and usable fresh/degraded resolution-8 H3 presence. UGC-only is insufficient. Same-revision responses may refresh this decision; stale responses describe current accepted state. The acknowledgment conveys configured responsibility at evaluation, not worker health, APNs success or receipt. See [meso server ownership and rollout](architecture/mesoscale-discussions.md#server-ownership-and-rollout) for configuration, production context and successor considerations.

## Successor considerations

Owner direction recorded during Signal knowledge recovery (2026-11-29): Forge will use the new installation paths only, without Signal's unauthenticated v1 mutation routes or temporary legacy first-claim compatibility. Preserve accountless identity, credential authority, atomic acceptance, consent and notification continuity, and regression guarantees rather than copying Signal's table layout or original overlap sequence.

The owner also confirmed that the current Signal API versions establish Forge's endpoint baseline (current v2 enrollment, v3 preferences/activity and v4 location; superseded device mutation versions are not required). See [current API baseline](api-endpoints.md#current-client-baseline) for the owner-approved current weather reads and canonical root paths; superseded routes and /api aliases are Signal compatibility only.

The owner also indicated trust-on-first-use is a likely approach for the Forge transition. This is a planning preference, not an approved transfer protocol: initial enrollment on new paths must be distinguished from legacy compatibility or replacement of established claims. Credential/installation data transfer, proof requirements for existing identities, ledger continuity, recovery and routing remain to be decided. No Forge implementation, deployment or ownership transfer is asserted. Cross-system decisions should be reconciled with Prompt_Fu when the migration contract is agreed.

## Implementation and regression evidence

- [DeviceInstallationModel](../Sources/App/Models/Device/DeviceInstallationModel.swift), [daily activity store](../Sources/App/Models/Device/InstallationActivityDailyStore.swift), [notification ledger model](../Sources/App/Models/Notification/NotificationLedgerModel.swift): separate identity-associated state.
- [InstallationCredentialStore](../Sources/App/Services/InstallationCredentialStore.swift) and [DeviceController](../Sources/App/Controllers/DeviceController.swift): encoding/verifier, enrollment, shared authorization and transaction boundaries.
- [DeviceControllerV3](../Sources/App/Controllers/DeviceControllerV3.swift): v3/v4 authority and initialization requirements.
- [Credential migration](../Sources/App/Migrations/CreateInstallationCredentials.swift): independent authority storage and guarded reversal.
- [InstallationCredentialControllerTests](../Tests/AppTests/InstallationCredentialControllerTests.swift): `enrollmentContract`, `malformedEnrollment`, `failedEnrollment`, `protectedMutationMatrix`, `ownerWriteEffects`, `populatedStateRejectsOverwrite`, `legacyClaimAndAuthorizedWrites`, `legacyBoundary`, `claimVersusLegacyWrite`, `concurrentClaims`, `additiveMigration`, `populatedMigrationRevertPreservesAuthority`. Preserve state and side-effect assertions and cross-connection contention, not just response codes.
- [DeviceV3ControllerTests](../Tests/AppTests/DeviceV3ControllerTests.swift): `routeMatrix` and `races` cover version fences and real route serialization in both commit orders.
- Historical rationale: [authority serialization](../.trail/learnings/2026-10-28-serialize-enrollment-and-all-device-writes-justinrooks.md), [credential rollback](../.trail/learnings/2026-10-28-refuse-credential-migration-rollback-after-enrollment-justinrooks.md), [Trail match interpretation](../.trail/learnings/2026-10-28-interpret-authority-transaction-trail-matches-against-justinrooks.md). Verify actual lock/read/write scope rather than treating lexical tool matches as proof of a race.

Additional consent and presence evidence:

- [Approved consent contract #379](https://github.com/justinrooks/arcus-signal/issues/379), [AddDeviceConsentRevision](../Sources/App/Migrations/AddDeviceConsentRevision.swift), [AddLocationEvidenceFence](../Sources/App/Migrations/AddLocationEvidenceFence.swift): monotonic consent, guarded migrations and durable geographic invalidation.
- [DeviceV3ControllerTests](../Tests/AppTests/DeviceV3ControllerTests.swift): acceptance, routeMatrix, races, presence, revocationFence, revocationFenceMigration, delayedRevocationFenceMigration, versionedMovement, sameCellEnrichment, presenceOrdering, equalCapture, fractionalPresence, eligibility, missingInstallationFailsClosed, mesoOwnership. Preserve real cross-session contention and no-mutation/side-effect assertions.
- [LocationFreshnessPolicy](../Sources/App/Infrastructure/Notifications/LocationFreshnessPolicy.swift), [freshness policy tests](../Tests/AppTests/LocationFreshnessPolicyTests.swift), [send freshness tests](../Tests/AppTests/NotificationSendJobFreshnessDecisionTests.swift), [reconciliation trigger](../Sources/App/Infrastructure/Notifications/PresenceReconciliationTrigger.swift): inclusive thresholds and usability.
- [NotificationCandidateStore](../Sources/App/Models/Notification/NotificationCandidateStore.swift), [NWS send](../Sources/App/Jobs/NotificationSendJob.swift), [meso send](../Sources/App/Jobs/MesoNotificationSendJob.swift), [NWS delivery boundary tests](../Tests/AppTests/NotificationSendJobDeliveryBoundaryTests.swift) (v3ClaimBoundary), [meso notification tests](../Tests/AppTests/MesoEventNotificationTests.swift): pre-send rechecks and failure/retry outcomes.
- Historical rationale: [revocation fence](../.trail/learnings/2026-11-09-fence-presence-across-observed-location-consent-justinrooks.md), [migration execution time](../.trail/learnings/2026-11-09-use-execution-time-for-revocation-fence-justinrooks.md), [capture-scoped UGC](../.trail/learnings/2026-11-11-scope-v4-ugc-evidence-to-the-justinrooks.md).

These references establish implementation and regression specifications; they do not independently establish current deployment, client adoption, TLS/logging configuration, or newly executed test results.
