# Installation identity, enrollment and authenticated device writes

This document owns Signal's installation identity and authority contract. For consent ordering, presence and targeting behavior, see [architecture](architecture.md). The successor planning notes below distinguish durable guarantees from Signal's temporary rollout mechanisms.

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

## Successor considerations

Owner direction recorded during Signal knowledge recovery (2026-11-29): Forge will use the new installation paths only, without Signal's unauthenticated v1 mutation routes or temporary legacy first-claim compatibility. Preserve accountless identity, credential authority, atomic acceptance, consent and notification continuity, and regression guarantees rather than copying Signal's table layout or original overlap sequence.

The owner also indicated trust-on-first-use is a likely approach for the Forge transition. This is a planning preference, not an approved transfer protocol: initial enrollment on new paths must be distinguished from legacy compatibility or replacement of established claims. Credential/installation data transfer, proof requirements for existing identities, ledger continuity, recovery and routing remain to be decided. No Forge implementation, deployment or ownership transfer is asserted. Cross-system decisions should be reconciled with Prompt_Fu when the migration contract is agreed.

## Implementation and regression evidence

- [DeviceInstallationModel](../Sources/App/Models/Device/DeviceInstallationModel.swift), [daily activity store](../Sources/App/Models/Device/InstallationActivityDailyStore.swift), [notification ledger model](../Sources/App/Models/Notification/NotificationLedgerModel.swift): separate identity-associated state.
- [InstallationCredentialStore](../Sources/App/Services/InstallationCredentialStore.swift) and [DeviceController](../Sources/App/Controllers/DeviceController.swift): encoding/verifier, enrollment, shared authorization and transaction boundaries.
- [DeviceControllerV3](../Sources/App/Controllers/DeviceControllerV3.swift): v3/v4 authority and initialization requirements.
- [Credential migration](../Sources/App/Migrations/CreateInstallationCredentials.swift): independent authority storage and guarded reversal.
- [InstallationCredentialControllerTests](../Tests/AppTests/InstallationCredentialControllerTests.swift): `enrollmentContract`, `malformedEnrollment`, `failedEnrollment`, `protectedMutationMatrix`, `ownerWriteEffects`, `populatedStateRejectsOverwrite`, `legacyClaimAndAuthorizedWrites`, `legacyBoundary`, `claimVersusLegacyWrite`, `concurrentClaims`, `additiveMigration`, `populatedMigrationRevertPreservesAuthority`. Preserve state and side-effect assertions and cross-connection contention, not just response codes.
- [DeviceV3ControllerTests](../Tests/AppTests/DeviceV3ControllerTests.swift): `routeMatrix` and `races` cover version fences and real route serialization in both commit orders.
- Historical rationale: [authority serialization](../.trail/learnings/2026-10-28-serialize-enrollment-and-all-device-writes-justinrooks.md), [credential rollback](../.trail/learnings/2026-10-28-refuse-credential-migration-rollback-after-enrollment-justinrooks.md), [Trail match interpretation](../.trail/learnings/2026-10-28-interpret-authority-transaction-trail-matches-against-justinrooks.md). Verify actual lock/read/write scope rather than treating lexical tool matches as proof of a race.

These references establish implementation and regression specifications; they do not independently establish current deployment, client adoption, TLS/logging configuration, or newly executed test results.
