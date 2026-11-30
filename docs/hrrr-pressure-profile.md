# HRRR Pressure Profile

Signal-owned acquisition, profile construction, validated pressure artifact preparation and recovery. See [Storm Setup](architecture/storm-setup.md) for response composition, Anvil evidence acceptance and viability interpretation, and [shared Arcus context](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) for system responsibilities.

## What It Does

Signal acquires HRRR GRIB data, samples an internally resolved H3 centroid, constructs the atmospheric column and sends the structured profile to Anvil. Anvil computes atmospheric diagnostics, not GRIB acquisition. The owner confirmed this intended successor responsibility split: Forge prepares data, Anvil computes. This is not evidence of implemented or deployed migration.

## Current Boundary

Surface wrfsfc acquisition may occur on request using NOMADS filtered subsets. Default target valid time is current UTC hour rounded down; candidate runs step backward 0–6 hours while forecast hour increases to preserve the target valid time. Pressure wrfprsf candidates start one cycle earlier with forecast hour increased by one, preserving valid time. Older run is not necessarily older valid-time evidence. Retain model/product/domain/run/forecast/valid time/field-set provenance; do not replace valid time with fetch time.

Surface tornado-v1 fields are requested over a centroid bounding box (default half-width .15°, half-height .175°). Exact-cycle anvil-surface-v1 uses the dedicated surface-row fields below. Pressure tornado-pressure-v2 selects HGT/TMP/DPT/UGRD/VGRD at 37 levels from 1000 to 100 mb in 25 mb steps (185 messages). Older field-set versions are historical identities, not a reason to mix artifacts. Native surface normalization and canonical output are described in [Storm Setup](architecture/storm-setup.md).

The pressure path uses direct-object IDX inventory and selected byte ranges (NOAA AWS bucket), not whole-file pressure download. Accept only HTTP 206 with nonempty non-text response, matching Content-Range and body length; reject ignored ranges (200), unsatisfiable ranges and malformed/mismatched content. No whole-file fallback. Pressure artifact warming is separate from NWS ingest and normal request-time pressure acquisition. Historical warmer testing recorded about 121 MiB even for the expanded subset, motivating background preparation rather than unpredictable request latency.

### Request-time artifact selection

The default API preview graph installs the pressure catalog. Search ready exact candidates in order by run/forecast/product/field set, requiring a usable nonempty regular local file. If no exact candidate is ready and usable, look for the newest eligible older ready artifact with matching product/field set, valid time strictly older than target and within the inclusive stale age bound (default two hours). Never substitute a future artifact. Mark stale selection explicitly in preview warnings. A selected exact artifact whose surface loading or profile assembly fails does not trigger further candidate fallback; report the classified failure. Missing exact/stale evidence degrades ordinary Storm Setup, not cold pressure acquisition. The non-catalog direct-object branch remains for alternate construction/testing; it is not the default configured API path.

## Exact-Cycle Surface Row

Every Anvil profile begins with a surface row from wrfsfc matching the selected pressure artifact's model, domain, run, forecast hour and valid time. No other cycle or fabricated row may substitute. This row is not necessarily the same run as the independently selected surface diagnostic snapshot; their valid-time alignment is checked separately.

| Field | HRRR level | Profile unit |
| --- | --- | --- |
| PRES | surface | mb (Pa / 100, retain Double precision) |
| HGT | surface | meters MSL |
| TMP | 2 m above ground | °C (K - 273.15) |
| DPT | 2 m above ground | °C (K - 273.15) |
| UGRD | 10 m above ground | m/s |
| VGRD | 10 m above ground | m/s |

The surface normalizer deterministically retains first matching nonnil values; all six must be finite, pressure >0 and <=200000 Pa. Surface-row failure stops profile assembly before Anvil dispatch. The owner explicitly confirmed retention of terrain corrections and actual model-derived surface conditions.

### Pressure profile construction

Group selected pressure samples by supported pressure level and exact variable descriptor; keep first nonnil matching value, normalize K to Celsius for TMP/DPT and preserve HGT in m MSL and winds in m/s. Skip unsupported/missing samples; retain only complete levels, ordered by descending pressure. Drop levels whose height is <= surface height + 1 m (current tolerance) rather than treating below-ground values as atmospheric evidence. Record dropped/missing levels, not interpolated or fabricated replacements. This is particularly important in elevated terrain.

Require at least five retained pressure levels plus the complete surface row. Surface height must be strictly lower than first retained level; surface pressure must exceed first retained pressure. Build equal-length nonempty arrays of six variables with strictly descending pressure and prepend actual surface values. Nonmonotonic retained-level heights generate warnings rather than Signal-side rejection. These checks are the implemented assembly contract, not comprehensive scientific validity checks. Preserve terrain-aware construction, exact cycle coherence, actual surface pressure, missing-data integrity and units; vertical resolution, tolerance and minimum count may be revisited with scientific justification.

## Validated pressure artifact lifecycle

Worker probe checks upstream IDX availability and catalog identities, dispatching warm jobs on the model-artifacts lane. The catalog is keyed by run/forecast/product/field-set; valid time is derived from the run and forecast. States pending, warming, ready, failed, expired distinguish acquisition obligation, ownership, availability and retention. Recent pending or active warming work and usable ready artifacts are not duplicated. Recover stale pending, abandoned warming leases, failed/eligible expired rows and ready rows with unusable local files. Probe recovery uses conditional updates; dispatch failure cannot overwrite a worker's newer warming or ready state. An unavailable IDX conflict updates observation metadata rather than invalidating existing usable work.

Warm job obtains a unique claim token and recovery lease. Only its claim may complete ready or failed; obsolete completion is no-op. The warmer requires complete pressure inventory before downloading, builds selected ranges, uses the separate pressure subset cache, validates with wgrib2 and checks message count against selection. Validation failure or count mismatch invalidates the cached subset before subsequent acquisition. Ready publication requires successful validation and owner-fenced catalog update; catalog lookup separately checks usable file. A database claim does not establish universal exactly-once file operations.

### Bounded failure and recovery

External cancellation propagates and leaves the warming claim recoverable. Owned whole-attempt timeout is classified transient and completes its own failure before acquisition retry, provided ownership persists; stale token cannot complete newer claim. HTTP transport/deadline failures narrowly classified transient may retry. Invalid range, incomplete inventory, malformed artifact or validation errors are terminal for the retry chain, not automatically retried due to error wording. A chain has three acquisition attempts with 30/120-second delayed continuations, not general queue auto-retry. A later probe may retry a failed artifact; no lifetime cap is implied.

When failure completion itself cannot persist, enqueue a distinct failure-completion job carrying the artifact identity, original claim token and sanitized bounded error summary. Default completion retries 15/60/300 seconds; no expensive acquisition replay from this job. Deferred/obsolete completion does not schedule acquisition continuation; dispatch failure or exhausted completion leaves recoverable work for probing. Error summaries redact token and location-like path/URL components and cap length at 512. Keep evidence of the failure boundary distinct from evidence of acquisition success.

Worker startup recovery of abandoned registered model-artifact queue jobs is distinct from catalog lease recovery; unknown/malformed queue entries are preserved and reported, failed reconciliation prevents worker startup. See [runtime ownership](architecture.md#runtime-ownership). No live readiness guarantee follows merely from successful queue handoff.

## Runtime Configuration

Code defaults, not verified production settings:

| Setting | Default / meaning |
| --- | --- |
| STORM_SETUP_CACHE_ROOT | Base root for the three separate caches. |
| STORM_SETUP_WGRIB2_PATH | Executable path; packaged path /usr/local/bin/wgrib2, local override supported. |
| STORM_SETUP_WGRIB2_TIMEOUT_SECONDS | 15 seconds. |
| STORM_SETUP_GRIB_MAX_BYTES | 200 MiB per subset maximum, not aggregate disk capacity. |
| STORM_SETUP_PRESSURE_ARTIFACT_PROBE_INTERVAL_SECONDS | 300 seconds. |
| STORM_SETUP_PRESSURE_ARTIFACT_MAX_STALE_AGE_SECONDS | 7200 seconds. |
| STORM_SETUP_PRESSURE_ARTIFACT_DELETE_GRACE_SECONDS | 3600 seconds. |
| STORM_SETUP_PRESSURE_ARTIFACT_CLEANUP_INTERVAL_SECONDS | 900 seconds. |
| STORM_SETUP_PRESSURE_ARTIFACT_HTTP_TIMEOUT_SECONDS | 30 seconds per IDX/range request; invalid/nonpositive/nonfinite uses default. |
| STORM_SETUP_PRESSURE_ARTIFACT_RECOVERY_TIMEOUT_SECONDS | 1800 seconds; normalized to at least one second. |
| STORM_SETUP_PRESSURE_ARTIFACT_WARM_TIMEOUT_SECONDS | 900 seconds; positive representable and shorter than recovery lease. Invalid/lease-incompatible falls back to min(900, half normalized lease). |
| STORM_SETUP_PRESSURE_ARTIFACT_FAILURE_COMPLETION_RETRY_DELAYS_SECONDS | 15,60,300 (positive bounded list). |
| ANVIL_PROFILE_ANALYSIS_BASE_URL | Configured Anvil endpoint base. |
| ANVIL_PROFILE_ANALYSIS_TIMEOUT_SECONDS | Configured analysis timeout; no default endpoint/timeout. |

Anvil analysis uses a single POST attempt; see [integration policy](architecture/storm-setup.md#anvil-integration-and-evidence-acceptance).

## Cache Layout

- grib-subsets/: geographically filtered surface data, including exact-cycle surface row subset; configured cache retention 12 hours.
- pressure-grib-subsets/: direct-object selected range artifacts, separately cataloged and managed.
- sampled-snapshots/: sampled surface output keyed by H3/model/product/domain/run/forecast/valid time/field set/rules version.

Sampled snapshot validation checks stored and derived key, source valid time and expiry; mismatches and unreadable records miss. Store atomically and materialize a surface-only snapshot, not Anvil evidence. Cache hits re-resolve current Anvil analysis; old cached profile analysis cannot become current canonical evidence. Surface cache writes are best effort; failure does not discard already usable output.

Pressure cleanup expires ready artifacts before later physical deletion, uses deletion grace and fenced claims, protects shared ready paths, directories and files outside configured root, handles missing file idempotently, retains metadata on deletion failure. Terminal retention uses strict 60-day valid-time cutoff subject to safe metadata/claim state. Separate surface-cache reclamation and rollout safeguards are currently in [deployment and recovery](operations/deployment-and-recovery.md#surface-cache-reclamation). Do not mix the pressure catalog lifecycle with surface cache cleanup or infer a global disk-capacity guarantee.

## Operational Diagnostics

Distinguish unavailable source/IDX, missing selected or retained levels, invalid surface field(s), malformed byte range, validation failure, wgrib2 execution failure, artifact age/status, timeout and completion failure. Preview/analysis debug records selected messages, range counts/bytes, pressure levels, missing/dropped level warnings, surfacePressureMb and surfaceSubsetCacheHit. Keep exact-cycle surface assembly diagnostics out of the normal current response. Evidence resolution logs distinguish artifact outcome and evidence status; see [Storm Setup](architecture/storm-setup.md#anvil-integration-and-evidence-acceptance). These diagnostics are not a guarantee of deployed health.

## Degraded and Deferred Modes

Keep unit tests isolated from live HRRR/NOMADS and Anvil calls. The original implementation trail and historical verification commands remain in the [archived pressure-profile progress record](plans/hrrr-pressure-profile-progress.md); they are not evidence of current execution.

No cold pressure acquisition in normal request path, no whole-file pressure fallback, no cross-cycle surface substitution, no invented values. Preserve bounded validated acquisition, coherent profile input, independent preparation and recovery of failed boundaries. Exact providers, cache layout, database/queue mechanisms, field-set resolution and timing values remain implementation choices. No new Forge design or live deployment inferred.

## Verification Record

Regression fixtures must use the actual shifted pressure candidate identities (with independent assertions for preserved valid time). Review both preview and dashboard lookup consumers whenever pressure key mapping changes; a shared lookup service does not prevent caller drift. Preserve signed Int64 H3 identity and explicit call-boundary inputs rather than ambient state.

- [Run resolver](../Sources/App/StormSetup/HrrrRunResolver.swift), [source models](../Sources/App/StormSetup/HrrrSourceModels.swift), [source tests](../Tests/AppTests/StormSetupHrrrSourceTests.swift): valid-time candidates, pressure prior cycle, field sets, direct-object source resolution.
- [Byte-range downloader](../Sources/App/StormSetup/HrrrPressureByteRangeDownloader.swift), [preview provider](../Sources/App/StormSetup/AnvilProfilePreviewProvider.swift), [catalog lookup](../Sources/App/StormSetup/PressureArtifactCatalogLookupService.swift), [preview tests](../Tests/AppTests/AnvilProfilePreviewProviderTests.swift), [catalog lookup tests](../Tests/AppTests/PressureArtifactCatalogLookupServiceTests.swift): exact before stale, no cold fallback, selected-artifact failure, cancellation.
- [Surface loader](../Sources/App/StormSetup/HrrrAnvilSurfaceProfileLoading.swift), [surface normalizer](../Sources/App/StormSetup/AnvilSurfaceProfileNormalizer.swift), [grouping](../Sources/App/StormSetup/StormSetupPressureProfileGrouper.swift), [request builder](../Sources/App/StormSetup/AnvilProfileRequestBuilder.swift), [surface tests](../Tests/AppTests/AnvilSurfaceProfileNormalizerTests.swift), [grouping tests](../Tests/AppTests/StormSetupPressureProfileGroupingTests.swift), [builder tests](../Tests/AppTests/AnvilProfileRequestBuilderTests.swift): complete exact-cycle row, unit/pressure precision, terrain exclusions and minimum levels.
- [Probe](../Sources/App/StormSetup/HRRRPressureArtifactProbeService.swift), [catalog store](../Sources/App/Models/Data/PressureArtifactCatalogStore.swift), [warming service](../Sources/App/StormSetup/PressureArtifactWarmingService.swift), [warm job](../Sources/App/Jobs/PressureArtifactWarmJob.swift), [completion job](../Sources/App/Jobs/PressureArtifactFailureCompletionJob.swift), [probe tests](../Tests/AppTests/HRRRPressureArtifactProbeServiceTests.swift), [warm tests](../Tests/AppTests/PressureArtifactWarmJobTests.swift), [completion tests](../Tests/AppTests/PressureArtifactFailureCompletionJobTests.swift): concurrent claims, validation, terminal/transient failure, cancellation/timeout race, obsolete token fencing and separate completion recovery.
- [Cleanup](../Sources/App/StormSetup/PressureArtifactCleanupService.swift), [cleanup tests](../Tests/AppTests/PressureArtifactCleanupServiceTests.swift), [sampled snapshot cache](../Sources/App/StormSetup/StormSetupSnapshotCache.swift), [snapshot cache tests](../Tests/AppTests/StormSetupSnapshotCacheTests.swift), [configuration tests](../Tests/AppTests/StormSetupConfigurationTests.swift).
- Historical [pressure profile progress](plans/hrrr-pressure-profile-progress.md), [warmer rationale](plans/hrrr-pressure-artifact-warmer-runbook.md) and [warm reliability progress](plans/pressure-artifact-warm-reliability-progress.md) provide rationale and earlier verification records, not current execution status.

No live HRRR, NOMADS or Anvil calls in unit tests. Source and regression assertions inspected in this recovery; tests not newly executed.
