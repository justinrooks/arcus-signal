# Deployment and recovery

Signal remains operable until explicit transfer and retirement. These are current operational safeguards and recovered rationale. The [release skill](../../.agents/skills/arcus-signal-release/SKILL.md) owns executable release procedure, authorization, backup creation/retention, gate flags and observation. [Installer](../../install) and [release tools](../../tools/) implement enforcement. Do not duplicate commands or infer authorization from this document.

## Release acceptance and recoverability

Stable SemVer release publication builds a versioned image containing both API and worker from the exact tag; source revision and image digest provide traceability. Publishing is not deployment. Explicit authorization applies to one version; the installer locks the checkout and requires a clean tracked tree, usable configuration, healthy existing PostgreSQL/Redis, published image, valid backup and non-downgrade. The release skill creates a fresh private validated archive; installer/preflight only verifies an existing archive (default maximum age 24 h). Archive readability is not proof of tested restoration. Do not expose credentials or dump contents. Backup cleanup is permitted only after complete installation, durable configuration verification and observation success; ambiguous newest archive or failure retains backups.

Deployment sequence: preflight and baseline, pull and verify image/binaries, migrate using production config, verify schema, replace only API/worker, verify both image identities/gates and HTTP health, atomically persist the image tag, verify saved Compose config without temporary shell overrides. Persisted tag prevents later ordinary Compose recreation from reverting release selection. Shell exports can shadow .env outside installer; verify the durable selection. A persistence or saved-configuration failure remains a deployment failure even with responsive containers. No automatic retry or rollback.

| Failure boundary | Recovery posture |
| --- | --- |
| Backup/preflight | Stop before replacement or migration; correct only with appropriate authorization. |
| Migration uncertain/completed | Inspect actual migration ledger and schema; process failure does not imply transactional rollback of the whole migration set. |
| Replacement or saved selection | Inspect actual API/worker images, gates, health, record and saved configuration. Do not assume both old or both new. |
| Observation incomplete or failed | Preserve all evidence and backups; investigate bounded sanitized evidence. |
| Rollback | Separately authorized and database-compatible. Selecting an earlier image does not revert schema/data; no implicit restore or schema repair. |

Private deployment.json records phase completion, migration state, previous/target images and persisted tag. Release observer samples at 0/2/7/12 minutes; retains recovered and unresolved findings, baseline context and attribution of delivery completions from rollout start. Completions before new worker verification are ambiguous, not evidence of the new release; a quiet window is unobserved, not failure. Observe downstream ingest, backlog, claims, metrics freshness and outcomes, not just liveness or rolling historical success counts. See [observability](observability.md). Fixed timing is Signal policy, not a future deployment requirement. Use standalone preflight/snapshot as documented in the skill; exit codes 0 passed, 1 attention, 2 invalid invocation, 3 unavailable prerequisites/collection, 4 unsafe/failed state. Docker access/inspection errors are collection failures, not absence of services.

## Coordinated delivery ownership

Meso gate defaults false in code, owner reports production enabled and working. Keep API/worker gate values coordinated in durable config, and explicitly distinguish baseline and target (including true-to-true release). Cutover authorization and physical/client readiness evidence are separate from release authorization; gate-off requires client ownership-refresh evidence, not just matching server config. The release skill owns flag syntax and checks. See [meso ownership and rollout](../architecture/mesoscale-discussions.md#server-ownership-and-rollout).

### Deployment and client-retirement gate

Before any SkyAware WatchEngine notification producer is removed, a deployed Arcus Signal release must show:

- presence-reconciliation intents are created for meaningful transitions, drain without a growing ready/dead backlog, and retain bounded failure metadata;
- reconciliation logs show plausible match and constrained-dispatch counts for H3 and UGC traffic without repeated exhaustion;
- constrained send-attempt telemetry reaches candidate resolution and records expected delivered, previously-claimed, stale, and zero-candidate outcomes;
- ledger rows confirm one `(installation_id, series_id, revision_urn)` claim across alert-driven and location-driven discovery, with failed or abandoned claims investigated under the existing delivery limitations.

Passing tests establishes release readiness, not production validation. Client WatchEngine removal is a separate campaign and is prohibited until these deployed observations succeed.

## Worker startup and maintenance

The [runtime architecture](../architecture.md#runtime-ownership) describes API/worker responsibilities and current queue lanes. Startup grace defaults to 5 s; model-artifact queue reconciliation precedes consumers and scheduling. Known registered abandoned model-artifact jobs are returned to waiting atomically; unknown/missing/malformed data and IDs are preserved and reported. Reconciliation failure prevents runtime startup (delayed path requests shutdown). Do not generalize this limited recovery into automatic replay of all queue lanes or delivery claims. Keep independent durable handoff recovery, bounded retries and catalog recovery as documented in [delivery](../architecture/notification-delivery.md), [targeting](../architecture/notification-targeting.md) and [HRRR profile](../hrrr-pressure-profile.md).

## Storage configuration

Keep Docker host bind-source paths distinct from container runtime paths. Verify resolved mount and environment privately before changing permissions; correct ownership and intended access (for example group-writable 0770 where appropriate), not blanket 0777 permissions that mask a missing mount. Never print secrets while inspecting resolved configuration.

## Surface cache reclamation

The worker runs `CleanupSurfaceCachesScheduledJob` every 60 seconds for the configured `grib-subsets` and `sampled-snapshots` roots only. Each root retains an incremental traversal cursor between passes, examines at most 500 filesystem entries per pass, and reads at most 1 MiB of metadata per candidate. Restart begins a new sweep. Expiry comes from the existing decoded record; removal requires expiry and metadata modification time to be at least ten minutes old. Grace affects deletion only; request freshness checks are unchanged. Unknown, malformed, unreadable, symlinked, or mismatched identities are retained. Cleanup uses descriptor-relative directory traversal without following symlinks and removes empty identity directories after unlinking recognized files. An interrupted publication can leave a body without metadata: only canonical HRRR surface identities with a regular, GRIB2-framed body and confirmed absent sidecar are reclaimed by modification age after the configured GRIB retention duration plus grace. Malformed, unreadable, or symlinked sidecars and unknown body/path formats remain untouched; orphan recognition reads only the eight-byte header and four-byte trailer.

`SurfaceCacheFileLease` defines the cooperative filesystem contract: one permanent root operation lock serializes cache filesystem operations and cleanup; 64 permanent reader-lock stripes protect GRIB result lifetimes. Stable hashing makes the stripes identical across processes. GRIB lookup/publication acquires a shared reader lease before releasing the operation lock; `HrrrFieldSampler` explicitly retains it through asynchronous sampling. Cleanup takes the operation lock and a nonblocking exclusive reader lease, skipping busy stripes. Existing invalidation also skips pinned files. Writers may atomically replace bytes for the same source identity while readers are pinned; cleanup cannot unlink those paths. Snapshot reads materialize their value before releasing the operation lock. No lock waits occupy the bounded filesystem executor; request lock acquisition retries cooperatively and honors cancellation. Lock files must never be deleted while participants run, since replacing a lock inode breaks coordination. There are at most 65 lock files per root.

For a stable tree of N entries, a sweep needs at most `ceil((N + 1) / 500)` scheduled passes per root; an entry skipped by a reader waits for a later sweep. Retention therefore includes the ten-minute grace, traversal lag, active reader lifetime, scheduler availability, and a new sweep after restart. This is not an aggregate disk capacity limit or a production capacity claim; sustained input beyond traversal capacity requires operational follow-up. Cleanup logs examined entries, removed files/logical bytes, and elapsed time per pass. Pressure-catalog files, leases, warming, stale fallback, scientific identities, and fresh Anvil evidence remain separately owned.

All readers and writers must participate before cleanup is enabled. During rollout from an older binary, stop the old API/worker processes before starting the new worker's cleanup schedule; ordinary overlapping old/new containers do not provide this guarantee. Stop cleanup before rollback to a nonparticipating binary. This code change does not authorize deployment or cleanup of production files.

## Forge direction (owner-approved vision)

Recover operational intent, not Signal's machinery. Preserve explicit authorized traceable deployments, recoverability before consequential data changes, independent schema/runtime/downstream verification, durable configuration, and evidence-driven recovery. Evaluate improved deployment automation and a .NET-appropriate migration strategy, recovery-point/recovery-time objectives, ASP.NET Core liveness/readiness and dependency checks, and telemetry-based acceptance rather than fixed observation intervals. Do not mandate the Bash installer, exact backup schedule, manual rollout sequence or current Compose topology.

Preserve workload isolation (expensive model processing must not starve timely delivery), explicit readiness, durable recovery without blind side-effect replay, bounded resources/backpressure, cooperative cancellation and safe reclamation. Evaluate hosted-service lifecycle, workload concurrency, scheduling/execution ownership, dependency resilience and storage lifecycle against actual Forge architecture. No requirement to reproduce Vapor queues, four lanes, Redis, filesystem locks or current timeout/schedule values. All active resource readers/writers must honor compatible reclamation coordination; a mixed-version rollout is a real boundary. No implementation choice, ownership transfer, live deployment or migration asserted.

## Evidence

- [Release skill](../../.agents/skills/arcus-signal-release/SKILL.md), [installer](../../install), [preflight](../../tools/release-preflight.sh), [observer](../../tools/release-observe.sh), [snapshot](../../tools/release-snapshot.sh), [atomic tag pinning](../../tools/lib/release-pin.py), [release tests](../../tools/tests/test_release.py), [pin tests](../../tools/tests/test_release_pin.py).
- [Worker runtime](../../Sources/App/Worker/WorkerRuntime.swift), [queue recovery](../../Sources/App/Worker/ModelArtifactQueueRecovery.swift), [recovery tests](../../Tests/AppTests/ModelArtifactQueueRecoveryTests.swift), [configuration](../../Sources/App/configure.swift).
- [Surface reclamation](../../Sources/App/StormSetup/SurfaceCacheCleanupService.swift), [reader leases](../../Sources/App/StormSetup/SurfaceCacheFileLease.swift), [cleanup tests](../../Tests/AppTests/SurfaceCacheCleanupTests.swift), [pressure cleanup tests](../../Tests/AppTests/PressureArtifactCleanupServiceTests.swift).

Source and regression evidence inspected/referenced; no production-host access, restore test, rollout or new test execution.
