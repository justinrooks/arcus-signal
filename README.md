# Arcus Signal

**Lifecycle: Legacy / Deprecated**

Arcus Signal is the existing backend supporting SkyAware's weather intelligence and location-aware notification delivery.

Arcus Forge is the strategic successor and future foundation of the Arcus backend platform. Signal remains responsible for its existing functionality until those responsibilities are explicitly transferred through verified migrations.

Deprecation does not imply decommissioning, completed migration, or a change in production routing.

## Responsibilities

- NWS alert ingestion, canonical revision management, and geographic coverage.
- SPC mesoscale discussion ingestion and coverage.
- Installation identity, authentication, consent, and presence management.
- Location-aware notification targeting, reconciliation, and APNs delivery.
- Storm Setup weather intelligence through HRRR acquisition and Anvil integration.
- Current air quality through AirNow.
- Operational monitoring and recovery.

## Runtime

Signal runs as two Vapor executables sharing PostgreSQL and Redis:

- `Run`: HTTP API and request-scoped services.
- `RunWorker`: Background processing, ingestion scheduling, targeting, and notification delivery.

See the [Arcus ecosystem documentation](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) for system responsibilities and backend evolution, and the [Signal documentation index](docs/README.md) for local architecture and contracts.

## Local SwiftPM

```bash
swift build
swift run Run migrate --yes
swift run Run serve --hostname 0.0.0.0 --port 8080
swift run RunWorker serve --hostname 0.0.0.0 --port 8081
swift test
```

`REDIS_URL` is required outside development/testing environments.
`DATABASE_URL` is required outside development/testing environments.
Optional tuning:

- `QUEUE_WORKER_COUNT` (default `1` for worker runtime)
- `REDIS_POOL_MAX_CONNECTIONS` (default `8`)
- `REDIS_POOL_CONNECTION_TIMEOUT_SECONDS` (default `30`)
- `WORKER_STARTUP_GRACE_SECONDS` (default `5`)

Current AQI endpoint configuration:

- `AIRNOW_API_KEY` (EPA AirNow API key; required on the API service to enable `GET /api/v1/air-quality/current`)

Meso notification rollout configuration:

- `MESO_NOTIFICATIONS_ENABLED` is shared by the API and worker and defaults to `false`.
- Enabling meso delivery requires valid sandbox and production APNs credential pairs on the worker. Worker startup fails with a configuration error if either environment is incomplete or invalid.
- The API receives only the rollout flag; APNs credentials and private keys remain worker-only.

Worker APNs configuration:

- `APNS_TEAM_ID` (Apple Team ID)
- `APNS_TOPIC` (APNs topic, usually the app bundle identifier)
- `APNS_SANDBOX_KEY_ID` (Apple Key ID for sandbox APNs auth)
- `APNS_SANDBOX_PRIVATE_KEY_PATH` (absolute path to mounted sandbox `.p8`)
- `APNS_PROD_KEY_ID` (Apple Key ID for production APNs auth)
- `APNS_PROD_PRIVATE_KEY_PATH` (absolute path to mounted production `.p8`)

APNs startup behavior:

- `development`/`testing`: missing or invalid APNs config logs a warning and disables APNs client setup.
- non-dev environments (including `production`): missing or invalid APNs config fails worker startup.

Development/testing Postgres fallback (when `DATABASE_URL` is absent):

- `DATABASE_HOST` (default `127.0.0.1`)
- `DATABASE_PORT` (default `5432`)
- `DATABASE_USERNAME` (default `arcus`)
- `DATABASE_PASSWORD` (default `arcus`)
- `DATABASE_NAME` (default `arcus_signal`)

Current migration set includes series/revision persistence, geolocation (`arcus_geolocation`), and target dispatch outbox (`target_dispatch_outbox`).

## Docker Compose

```bash
ARCUS_SIGNAL_IMAGE_TAG=development docker compose up --build
```

Compose requires an explicit `ARCUS_SIGNAL_IMAGE_TAG`; missing or empty values fail
configuration instead of selecting `latest`. Use `development` for local builds.

Compose sets defaults for queue tuning env vars (`QUEUE_WORKER_COUNT`, `REDIS_POOL_MAX_CONNECTIONS`, `REDIS_POOL_CONNECTION_TIMEOUT_SECONDS`, `WORKER_STARTUP_GRACE_SECONDS`) and the shared `MESO_NOTIFICATIONS_ENABLED` rollout gate (`false`).

Compose APNs wiring (worker only):

- `APNS_TOPIC` defaults to `com.skyaware.app`.
- `APNS_SANDBOX_PRIVATE_KEY_PATH` defaults to `/run/secrets/apns/AuthKey-sandbox.p8` inside the worker container.
- `APNS_PROD_PRIVATE_KEY_PATH` defaults to `/run/secrets/apns/AuthKey-prod.p8` inside the worker container.
- `APNS_SANDBOX_P8_HOST_PATH` controls the host-side sandbox `.p8` bind mount path (default `./.secrets/apns/AuthKey-sandbox.p8`).
- `APNS_PROD_P8_HOST_PATH` controls the host-side production `.p8` bind mount path (default `./.secrets/apns/AuthKey-prod.p8`).
- `APNS_SANDBOX_KEY_ID`, `APNS_PROD_KEY_ID`, `APNS_TEAM_ID`, and `APNS_TOPIC` are read from environment and passed only to the worker service.
- The shared `MESO_NOTIFICATIONS_ENABLED` value is passed to both API and worker; when true, the worker requires both APNs environments to be configured.

Example:

```bash
mkdir -p .secrets/apns
# copy your real keys to .secrets/apns/AuthKey-sandbox.p8 and .secrets/apns/AuthKey-prod.p8
APNS_SANDBOX_KEY_ID=ABC123SANDBOX \
APNS_PROD_KEY_ID=XYZ789PROD \
APNS_TEAM_ID=TEAM123456 \
APNS_TOPIC=com.skyaware.app \
ARCUS_SIGNAL_IMAGE_TAG=development docker compose up --build
```

For production deployments, prefer Docker secrets or an external secret manager over direct bind mounts.

Services:

- `api` on `:8080` (`GET /health`)
- `worker` on `:8081` (`GET /health`)
- `redis` on `:6379`
- `postgres` on `:5432`

The worker uses Vapor Queues scheduled jobs to dispatch `IngestNWSAlertsJob` every 60 seconds (`minutely().at(0)`).

## Releases

Arcus Signal server versions use stable SemVer tags in the form `vMAJOR.MINOR.PATCH` (for example, `v1.1.0`). Publishing a non-prerelease GitHub Release is the production container build boundary; pull requests, merges to `main`, and raw tag pushes do not publish production images.

Each release builds the exact release tag and publishes one image containing both the `Run` API and `RunWorker` worker. The immutable `vMAJOR.MINOR.PATCH` image tag is authoritative. The same image is also tagged with its source revision for traceability, while `latest` is only a convenience pointer to the most recently published stable release.

The release version and full source revision are stored in the runtime image as `ARCUS_SIGNAL_VERSION` and `ARCUS_SIGNAL_REVISION`, along with corresponding OCI image labels. Local Compose builds retain the Dockerfile defaults `development` and `unknown` when release metadata is absent.

Publishing an image does not deploy it. Production deployment remains a separate, explicit operation.

### Production deployment

Use the repository-local [release skill](.agents/skills/arcus-signal-release/SKILL.md) for an explicitly authorized stable version. It owns fresh database backup, one installer invocation, durable image/gate verification, downstream observation and safe backup retention. The installer does not create backups. See [deployment and recovery](docs/operations/deployment-and-recovery.md) for safety boundaries, migration uncertainty and operational rationale, and [observability](docs/operations/observability.md) for interpreting evidence. Never infer deployment or gate-change authorization from release publication; no automatic retry, rollback or restore.

## Documentation

Start with the [Signal documentation index](docs/README.md). Detailed endpoint behavior, validation rules, and examples are documented in [docs/api-endpoints.md](docs/api-endpoints.md).
