# API Endpoint Reference

Signal's local wire and acceptance reference, based on [API registration](../Sources/App/apiRoutes.swift), [controllers](../Sources/App/Controllers/) and the exact ArcusCore dependency pinned in [Package.resolved](../Package.resolved). For domain behavior, consult the linked Signal-owned specifications. Shared ecosystem responsibilities remain in [Prompt_Fu](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md). This describes source behavior, not a deployed route inventory or proof of client cutover.

## Runtime split

- API (Run, default localhost:8080): client, operator and conditionally enabled development routes.
- Worker (RunWorker, default localhost:8081): GET /health only.
- Canonical client routes are rooted at /vN. Collections registered through registerOnAPIRoots also accept /api/vN with identical handlers. Health and operator dashboard/metrics do not use that alias helper.

## Current client baseline

Owner-approved successor baseline: retain the following current endpoint generations and their required behavior/wire contracts, not superseded device mutations, v1 alert lookup, placeholder device listing or /api aliases. Operational/development interfaces are separate concerns. New-path support is not evidence of migration, rollout or retirement of existing Signal compatibility.

| Method | Canonical route | Authority |
| --- | --- | --- |
| POST | /v2/devices/enroll | Installation credential binding |
| POST | /v3/devices/preferences | Consent and APNs binding |
| POST | /v3/devices/foreground-activity | Daily activity fact |
| POST | /v4/devices/location-snapshots | Capture-scoped geographic presence |
| GET | /v2/alerts | Current NWS series |
| GET | /v1/mesos | SPC discussion snapshots |
| GET | /v1/storm-setup/current | Atmospheric assessment |
| GET | /v1/air-quality/current | Current AQI observation |

### Wire conventions

Signal pins ArcusCore 0.7.0, revision [4b8cd2d](https://github.com/justinrooks/ArcusCore/tree/4b8cd2db056cbda14303d6165bf9b73bea4d48c6). DTO links below are pinned evidence of the existing wire contract, not a requirement to retain the deprecated Swift package. JSON field names, optionality, enum raw values, units, integer precision, and date representations matter across languages.

- Ordinary Vapor JSON content uses ISO-8601 dates (UTC on encoding); V4 capturedAt accepts whole and fractional seconds. APNs encoder also uses ISO-8601 dates.
- Alerts and mesos deliberately use Foundation's default JSONEncoder numeric dates: seconds since 2001-01-01T00:00:00Z, not Unix epoch. Preserve wire behavior unless explicitly coordinating a client change.
- H3 IDs are signed 64-bit integers, not floating-point numbers; use exact integer handling. HTTP query parameters are decimal text. Consent revision is positive signed Int64.
- Device mutations use JSON bodies; authenticated mutations require exactly one `Authorization: Bearer <credential>` header. The body installationId identifies the credential owner, not authorization itself. No raw credentials in logs or URL.
- HTTP success is not proof of accepted mutation, eventual queue processing, APNs acceptance or receipt. Inspect endpoint-specific acknowledgment.

## Installation endpoints

[Installation identity, consent and presence](device-enrollment.md) owns ordering, validation, authentication, privacy and eligibility rules. The following is the wire summary.

### POST /v2/devices/enroll

Required body installationId (UUID string), credential (canonical 32-byte base64url secret; unpadded or valid single trailing padding). No bearer required on initial enrollment. Response 200 {"status":"accepted"} for first binding or same credential replay; malformed 400, conflicting credential 409. Does not create delivery registration or location presence. See [enrollment contract](device-enrollment.md#enrollment-contract) and [request DTO](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/InstallationEnrollmentRequest.swift).

### POST /v3/devices/preferences

Bearer authenticated; required installationId, consentRevision (>0), consent object containing isSubscribed, mesoNotificationsEnabled, locationSharingEnabled, locationAuthorization (always|whenInUse|denied|restricted|notDetermined|unknown). Required apnsEnvironment (prod|sandbox), platform (iOS|watchOS), osVersion, appVersion, buildNumber (nonblank versions). Optional apnsDeviceToken: missing/null preserves both token and environment; supplied token must be nonblank and updates both. Tokenless initialization is supported.

Response 200 contains status (accepted|unchanged|stale), acceptedConsentRevision, receivedAt, serverOwnsMesoNotificationDelivery. Accepted advances consent; unchanged permits same-revision metadata/binding updates only for identical consent; stale describes current server state without applying submitted changes. Equal revision with conflicting consent is 409. Missing/invalid auth is 401 for a well-formed request; invalid payload 400. Do not apply stale acknowledgments to a newer local revision. Ownership acknowledgment is configured responsibility, not delivery evidence. See [DTOs](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/DevicePreferencesV3.swift).

### POST /v4/devices/location-snapshots

Bearer authenticated and requires initialized v3 consent (otherwise 409 for valid credential). Uses DeviceLocationSnapshotV3Payload; V4 changes acceptance semantics, not the DTO.

Required installationId, capturedAt, locationAgeSeconds, horizontalAccuracyMeters, cellScheme (h3|ugc-only), source (`foregroundPrime`, `foregroundActivate`, `foregroundLocationChange`, `manualRefresh`, `backgroundRefresh`, `backgroundLocationChange`, `onboarding`, `settingsPreference`, `unknown`; see [pinned LocationUploadSource](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/LocationUploadSource.swift)). Optional h3Cell and h3Resolution as a pair (positive Int64, 0...15; required for h3 scheme), county, zone, fireZone, countyLabel, fireZoneLabel. Age/accuracy finite and nonnegative; capture no more than 300 seconds in the future. Signal's ingress checks positive integer and declared resolution, not full H3 cell validity or encoded resolution agreement; notification eligibility is stricter. No consent, APNs token, raw coordinates or version metadata in this observation contract.

Response 200 contains status (accepted|stale|ignored), receivedAt. Ignored means location not permitted; stale means capture at/before consent fence, older or incompatible equal-time evidence. Neither is a state update. Accepted can create/update presence, including compatible same-capture enrichment. Newer captures retire old enrichment even when the H3 cell is unchanged. See [V4 observation-only presence](device-enrollment.md#v4-observation-only-presence), [ordering and ties](device-enrollment.md#presence-ordering-and-timestamp-ties) and [payload DTO](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/DeviceLocationSnapshotV3Payload.swift). Malformed 400, invalid authority 401.

### POST /v3/devices/foreground-activity

Body installationId (UUID), valid bearer and initialized v3 consent required. Response 204 with no body. Idempotent UTC receipt-day fact per installation; repeated same-day activity is not another daily record. Does not refresh presence, consent or token binding. Invalid payload 400, invalid authority 401, absent initialized consent 409.

## Weather reads

These are current weather reads; the retained /api variants invoke the same controllers. The alerts heading retains its historical alias for existing links.

## `GET /api/v2/alerts`

Canonical GET /v2/alerts. See [NWS alert lifecycle and coverage](architecture/alert-lifecycle.md) for authoritative acceptance and terminal-state rules.

- Query params:
  - `id` (optional, Arcus series UUID; maps to `arcus_series.id` / APNs hot-alert `arcusAlertId`)
  - `sent` (optional; currently ignored for lookup behavior)
  - `county` (optional)
  - `forecast` (optional)
  - `fire` (optional)
  - `h3` (optional, must be `> 0` when present)
- Lookup modes:
  - Targeted lookup: provide `id` only (plus optional `sent`) to fetch exactly one current alert by `arcus_series.id`, including either cancellation state for as long as the series is retained, regardless of the collection window.
  - Collection lookup: provide one or more of `county`, `forecast`, `fire`, `h3`. Results include alerts that are active at evaluation time, plus `expired` or `ended` alerts whose known terminal time falls within the previous hour. Both cancellation states are included for one hour after canonical `currentRevisionSent`, including the exact cutoff and independently of prior expiration. Active rows whose known `expires` or `ends` time has passed, and older terminal history, are excluded.
  - `id` is mutually exclusive with `county`, `forecast`, `fire`, `h3`.
- Response: `200 OK` JSON array of alert payloads.
- Error:
  - `400 Bad Request` when no valid filter is provided.
  - `400 Bad Request` when `h3 <= 0`.
  - `400 Bad Request` when `id` is malformed or combined with location filters.
  - `404 Not Found` when targeted `id` does not match an existing series.

Example:

```bash
curl -i "http://localhost:8080/v2/alerts?county=COC001&forecast=COZ041"
```

Targeted example:

```bash
curl -i "http://localhost:8080/v2/alerts?id=11111111-1111-1111-1111-111111111111"
```

### NWS cancellation reconciliation limits

The v1/v2 collection cancellation window is bounded and location-matched. Normal successful refresh can reconcile a cached alert when its explicit terminal payload is returned. Omission, unknown/deleted IDs, transport failure, and cache fallback are not cancellation evidence. Devices offline beyond the one-hour window may not reconcile automatically. Targeted lookup provides explicit recovery for a retained series, but does not imply automatic client reconciliation after missing that window.

Collection matching uses the current canonical UGC codes or current revision's accepted H3 coverage. Canonical revision acceptance invalidates previous coverage (#354); cancellation responses never restore historical geometry or H3. A cancellation with no polygon/H3 can still match UGC. If its UGC codes changed or are missing and it has no matching current coverage, ordinary collection refresh may omit it even for a previously affected device. This contract does not guarantee cancellation delivery to every previously affected device.

Wire values remain `state: "cancelled"` with `messageType: "update"` for VTEC CAN updates, and `state: "cancelled_in_error"` with `messageType: "cancel"` for CAP Cancel. The client compatibility contract recognizes the former by state and the latter by message type. Revision timestamps remain authoritative; this response policy does not alter monotonic acceptance or non-destructive omission.

## `GET /v1/mesos`

Also available at `/api/v1/mesos`. Returns a JSON array of ArcusCore
`MesoscaleDiscussionPayload` values, ordered by issued time descending and stable
product ID ascending. Dates use the default JSONEncoder representation (seconds
since Apple's reference date), matching the alerts API.

- No query: every currently active discussion, including products without geometry.
- `h3=<signed decimal Int64>`: active discussions whose persisted resolution-8
  cover contains the requested valid resolution-8 H3 cell. No ring or geography fallback.
- `id=SPC-MD-<four-digit issue year>-<unpadded MD number>`: one retained canonical
  product, including expired products, or `404` if unknown.
- `id` and `h3` together, malformed IDs, and invalid/wrong-resolution cells return `400`.
- Active means `validStart <= now < validEnd`; empty collections return `200` with `[]`.
- Responses include a weak `ETag` derived from the full returned payload. Matching
  `If-None-Match` tags (including lists and `*`) return `304` with no body. Product
  changes and collection membership changes invalidate the validator.

See [SPC mesoscale discussions](architecture/mesoscale-discussions.md) for canonical identity, coverage and eligibility. Geometry-free products are valid readable snapshots; absence is not a new cancellation event. ETag uses SHA-256 of deterministic sorted-key emitted JSON, not merely identity or issuance time; a matching strong form of the same hash is accepted as well.

## GET /v1/storm-setup/current

Required h3 decimal signed Int64; invalid/missing cell 400. The resolver validates actual cell but does not require resolution 8. Response 200 [StormSetupCurrentResponse](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/StormSetup/StormSetupCurrentResponse.swift): setup, ingredients (canonical/diagnostics), optional profileAnalysis, tornadoViability. No usable surface candidate normally 503, exhausted sampling/internal failures may be 500; explicit insufficient normalized data maps 422 if surfaced directly. Anvil failure with usable surface evidence can return degraded success. See [Storm Setup](architecture/storm-setup.md) and [HRRR profile](hrrr-pressure-profile.md). This is not a prediction or warning endpoint.

## GET /v1/air-quality/current

Required h3 decimal signed Int64; missing/noninteger 400; configured provider validates actual cell via shared centroid resolver. Disabled provider can return 503 without resolving the cell. Response 200 [AirQualityCurrentResponse](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/AirQualityCurrentResponse.swift): aqi (nonnegative Int), optional category (identifier/name), optional primaryPollutant, observedAt (ISO-8601), sourceIdentifier (airnow). Select maximum usable AQI among observations with valid time, not average; missing/disabled/upstream failure returns 503, not zero. Cache successful usable or empty normalized observations by H3 with the fixed 45-minute lifetime; transport/parse failures are not successful cache entries. See [current air quality](architecture/air-quality.md) for acquisition, observation quality, cache and failure semantics. See [AirNow dependency visibility](operations/observability.md#airnow-dependency-visibility) for operational evidence.

## APNs weather-product identity

Current typed [HotAlertAPNsPayload](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/HotAlertAPNsPayload.swift) directs client targeted refresh; it is not a serialized weather snapshot.

| Field | NWS | Meso |
| --- | --- | --- |
| productKind | nwsAlert | mesoscaleDiscussion |
| resourceID | Canonical series UUID | SPC-MD-year-number |
| arcusAlertId | Same UUID, compatibility key | Absent |
| revisionSent | Optional revision metadata, ISO-8601 | Absent |

Legacy alert-only payload without discriminator decodes as nwsAlert. Typed payload requires a nonblank resolved resource identity (typed NWS may decode the legacy alert ID); conflicting NWS IDs or meso with legacy alert ID reject. Targeted refresh uses resourceID with appropriate API; NWS sent query is not a historical revision selector. Typed identity is the successor contract; retain old NWS keys only if supported client versions require them at coordinated cutover. See [delivery](architecture/notification-delivery.md) and [meso policy](architecture/mesoscale-discussions.md).

## Legacy compatibility (Signal only)

V1 mutations require DEVICE_LEGACY_WRITES_ENABLED=true (default) and unclaimed installation; they cannot mutate claimed UUIDs, even with bearer. V2 preferences, location and activity require valid bearer and reject promoted consent installations with 409. V3 location remains authenticated but uses superseded patch/equal-time semantics; use V4 for capture-scoped acceptance. V2 enrollment remains current. Do not fall back from V4 to V3 or from authenticated to unauthenticated mutations. See [legacy compatibility](device-enrollment.md#legacy-compatibility-and-retirement).

## `GET /api/v1/devices`

- Runtime: API
- Purpose: placeholder device endpoint (not a device listing)
- Response: `200` with custom reason phrase `fetch the devices`

Example:

```bash
curl -i http://localhost:8080/api/v1/devices
```

## `POST /api/v1/devices/location-snapshots`

- Runtime: API
- Purpose: legacy combined installation + location mutation; v2 uses the same payload with bearer. A stale location may still update legacy installation metadata. The ok response does not attest to accepted presence.
- Success response: `200 OK`

```json
{
  "status": "ok",
  "receivedAt": "2026-05-09T22:00:00Z"
}
```

Required body schema (`application/json`):

- `capturedAt` (ISO8601 date)
- `locationAgeSeconds` (`>= 0`)
- `horizontalAccuracyMeters` (`>= 0`)
- `cellScheme` (`h3` or `ugc-only`)
- `apnsDeviceToken` (non-empty)
- `installationId` (UUID string)
- `source` (`foreground|backgroundRefresh|significantChange|manual|unknown`)
- `auth` (`always|whenInUse|denied|restricted|notDetermined|unknown`)
- `appVersion` (non-empty)
- `buildNumber` (non-empty)
- `platform` (`iOS|watchOS`)
- `osVersion` (non-empty)
- `apnsEnvironment` (`prod|sandbox`)

Optional:

- `h3Cell` and `h3Resolution` (must be provided together)
- `county`, `zone`, `fireZone`, `countyLabel`, `fireZoneLabel`, `isSubscribed`, `mesoNotificationsEnabled`

Validation rules:

- `installationId` must be a valid UUID.
- `h3Cell` must be `> 0` when provided.
- `h3Resolution` must be in `0...15` when provided.
- `capturedAt` cannot be more than 5 minutes in the future.
- If `cellScheme = h3`, then both `h3Cell` and `h3Resolution` are required.

Common errors:

- `400 Bad Request` on enum mismatch, UUID parse failure, bounds issues, pair mismatch.

## `POST /api/v1/devices/preferences`

- Runtime: API
- Purpose: legacy preference sync; v2 uses the same payload with bearer.
- Success response: `200 OK`

```json
{
  "status": "ok",
  "receivedAt": "2026-05-26T22:00:00Z",
  "serverOwnsMesoNotificationDelivery": false
}
```

Required body schema (`application/json`):

- `installationId` (UUID string)
- `apnsDeviceToken` (non-empty after trimming)
- `apnsEnvironment` (`prod|sandbox`)
- `platform` (`iOS|watchOS`)
- `osVersion` (non-empty)
- `appVersion` (non-empty)
- `buildNumber` (non-empty)
- `auth` (`always|whenInUse|denied|restricted|notDetermined|unknown`)
- `isSubscribed` (`true|false`)

Optional:

- `source` (diagnostic string)
- `reason` (diagnostic string)

Validation behavior:

- `installationId` must be a valid UUID.
- `apnsDeviceToken`, `osVersion`, `appVersion`, and `buildNumber` must be non-empty after trimming.
- `apnsEnvironment`, `platform`, and `auth` must match supported enum values.

Behavior notes:

- Updates installation only (insert-or-update semantics); optional mesoNotificationsEnabled updates its legacy preference. Legacy ownership acknowledgment uses gate/subscription/meso preference, not the full v3 usable-presence decision.
- Does not create or update `device_presence`.
- Existing location presence rows remain unchanged.

Privacy/logging note:

- Handler logs token suffix, not full token; legacy location handler also logs geographic/installation metadata. Treat logs as private.
- This endpoint accepts no location fields and therefore does not log location data.

## `GET /api/v1/alerts`

- Runtime: API
- Query params:
  - `ugc` (optional)
  - `fire` (optional)
  - `h3` (optional, must be `> 0` when present)
- At least one of `ugc`, `fire`, `h3` is required.
- Collection results include alerts that are active at evaluation time, plus alerts in `expired` or `ended` state whose known terminal time falls within the previous hour. Active rows whose known `expires` or `ends` time has passed are excluded. Both `cancelled` and `cancelled_in_error` are also included when persisted canonical `currentRevisionSent` is between evaluation time minus one hour and evaluation time (inclusive). Cancellation eligibility is independent of `expires`, `ends`, `updated`, and `lastSeenActive`. Older cancellations and other historical states are excluded.
- Response: `200 OK` JSON array of alert payloads.
- Error: `400 Bad Request` when no filter is provided or `h3 <= 0`.

Example:

```bash
curl -i "http://localhost:8080/api/v1/alerts?ugc=COC001"
```

### Other superseded device routes

- POST /v1/devices/foreground-activity and /v2/devices/foreground-activity: installationId only, 204; legacy authority rules above.
- POST /v2/devices/location-snapshots and /v2/devices/preferences: same legacy schemas as v1, valid bearer required.
- POST /v3/devices/location-snapshots: observation-only v3 DTO and acceptance/status response, but legacy patch/equal-time behavior rather than V4 capture-scoped enrichment.

## Operational interfaces (not client baseline)

## `GET /health` (API)

- Runtime: API
- Purpose: basic liveness check
- Response: `200 OK` with empty body

Example:

```bash
curl -i http://localhost:8080/health
```

## `GET /health` (Worker)

- Runtime: Worker
- Purpose: worker liveness check
- Response: `200 OK` body `ok`

Example:

```bash
curl -i http://localhost:8081/health
```

## `GET /api/v1/notifications`

Canonical GET /v1/notifications; legacy /api alias retained.

- Runtime: API
- Query param:
  - `status` optional
  - Allowed values: `all`, `claimed`, `sent`, `failed`
- Behavior:
  - no `status`: returns all rows
  - `status=all`: returns all rows
  - otherwise filters by exact status; retrying is a ledger state but not an accepted filter (use all)
- Response: `200 OK` JSON array of NotificationLedgerModel, not a stable client DTO
- Error: `400 Bad Request` for unsupported status

Example:

```bash
curl -i "http://localhost:8080/api/v1/notifications?status=sent"
```

## `GET /v1/metrics`

- Runtime: API
- Purpose: return operator dashboard snapshot JSON
- Success: `200 OK` with `OperatorDashboardSnapshotResponse`
- If no snapshot exists yet: `503 Service Unavailable` with reason `Operator dashboard snapshot unavailable.`

Example:

```bash
curl -i http://localhost:8080/v1/metrics
```

## `GET /dashboard`

- Runtime: API
- Purpose: return operator dashboard HTML
- Response:
  - `200 OK` HTML when snapshot exists
  - `503 Service Unavailable` HTML unavailable page when snapshot missing

Example:

```bash
curl -i http://localhost:8080/dashboard
```

Dashboard subpages /dashboard/models, /dashboard/installations, /dashboard/nws, /dashboard/mesos and /dashboard/delivery follow the same snapshot success/unavailable policy. Snapshot age and worker generation matter; a successful HTML/JSON response does not establish live pipeline health.

**Access boundary:** Notification ledger, metrics and dashboard handlers have no controller-level authentication in inspected source. They are operator interfaces, not public client requirements. Deployment perimeter/access controls were not verified; do not infer internet exposure or assume these are protected. Preserve as an operational security review item (see [#378](https://github.com/justinrooks/arcus-signal/issues/378)); do not reproduce unrestricted diagnostic access in Forge. Liveness endpoints do not attest to readiness or end-to-end processing.

## Development interfaces (not client baseline)

## `POST /api/v1/dev`

Canonical POST /v1/dev; /api alias retained.

- Runtime: API
- Purpose: enqueue fixture replay ingest job (non-production only)
- Request body:

```json
{
  "fixtureName": "nws-series-geometry-v1",
  "runLabel": "manual-replay-001"
}
```

Behavior by environment:

- `production`: returns `404 Not Found`
- non-production: validates payload and enqueues `IngestNWSAlertsJob`

Success response (non-production): `202 Accepted`

```json
{
  "status": "accepted",
  "source": "fixture",
  "fixtureName": "nws-series-geometry-v1",
  "runLabel": "manual-replay-001",
  "queuedAt": "2026-05-09T22:00:00Z"
}
```

Validation:

- `fixtureName` is required and must be non-empty after trimming.

202 acknowledges Redis handoff, not successful ingest, fixture processing or delivery. Use isolated nonproduction infrastructure; see [NWS replay runbook](replay-ingest-runbook.md).

### GET /v1/dev/anvil/profile-preview and /v1/dev/anvil/profile-analysis

Both (and /api aliases) register with ARCUS_DEBUG_ENDPOINTS_ENABLED=true (trimmed case-insensitive) and handlers reject production with 404. h3 signed Int64 query; malformed/missing 400. Preview returns assembled request/debug without invoking Anvil. Analysis adds Anvil response. Unavailable upstream 503, unusable profile 422, internal execution 500; analysis transport/status/decode failure 502, timeout 504. These are separate diagnostic paths, not equivalent to degraded Storm Setup success. See [HRRR profile](hrrr-pressure-profile.md).

### POST /v1/dev/notification-test

Also /api alias. Requires development environment, ARCUS_MESO_NOTIFICATION_TEST_ENABLED=true and dedicated ARCUS_MESO_NOTIFICATION_TEST_BEARER_SECRET at least 32 UTF-8 bytes; otherwise route absent (404). Independent of general debug switch. Valid bearer required (401 before body processing). Body installationId UUID, h3Cell valid res-8 signed Int64, type meso. Unknown installation 404, invalid payload 400. 202 returns status accepted, productID, validEnd, installationId, notificationStatus pending|disabled. This is canonical acceptance, not delivery. Requested installation is correlation/registration check, NOT recipient restriction. Use only isolated controlled development deployments. See [test runbook](meso-notification-test-runbook.md) and [synthetic testing contract](architecture/mesoscale-discussions.md#controlled-synthetic-testing). Broader synthetic verification is a deferred successor capability, not an initial Forge API requirement.

## Postman collection

Existing [exported collection](postman/arcus-signal.postman_collection.json) and [native collection](../postman/collections/Arcus%20Signal%20API/) are historical/manual examples, not complete current contract coverage. Examples use legacy /api prefixes, older device routes and diagnostics; do not use them as the Forge baseline. The eight current client routes and their negative/acceptance cases need representative coverage in any successor verification. Preserved for Signal maintenance without rebuilding the deprecated API collection. Neither collection establishes complete coverage. Use the current reference and authenticated regression fixtures for verification; no collection execution or rewrite performed.

## Regression evidence and successor handoff

- [Device routes](../Sources/App/Controllers/DeviceController.swift), [v3/v4 handlers](../Sources/App/Controllers/DeviceControllerV3.swift), [device regression suite](../Tests/AppTests/DeviceV3ControllerTests.swift): tokenless enrollment/consent, stale/unchanged, ownership acknowledgment, authorization aliases, revocation, precision and capture-scoped enrichment; actual SkyAware uploader bodies are retained in uploaderWireBodies (#412).
- [Alert controller](../Sources/App/Controllers/AlertsController.swift) and [alert lifecycle evidence](architecture/alert-lifecycle.md#implementation-and-regression-evidence); [meso controller](../Sources/App/Controllers/MesosController.swift), [meso controller tests](../Tests/AppTests/MesosControllerTests.swift) for geographic/targeted reads and cache validators.
- [Storm Setup controller](../Sources/App/Controllers/StormSetupController.swift), [controller tests](../Tests/AppTests/StormSetupControllerTests.swift), [response DTO tests](../Tests/AppTests/StormSetupCurrentResponseDTOTests.swift), [air quality controller](../Sources/App/Controllers/AirQualityController.swift), [provider](../Sources/App/AirQuality/AirQualityProvider.swift).
- [API bootstrap](../Sources/App/configure.swift), [debug registration configuration](../Sources/App/Extensions/DebugEndpointsConfiguration.swift), [operator controller](../Sources/App/Controllers/OperatorDashboardController.swift), [ledger controller](../Sources/App/Controllers/NotificationsController.swift).

Preserve current supported contracts with explicit client/server compatibility tests, including date epoch, exact integer encoding, optional fields, monotonic acceptance, auth and negative cases. No requirement to preserve ArcusCore implementation, legacy generations or aliases. This document is Signal-owned until explicit transfer. No migration or live deployment claim. Sources and representative test assertions inspected; tests and live endpoint checks not executed.
