# Current air quality

Signal owns current AQI acquisition and normalization until an explicitly coordinated transfer. This is its existing behavioral contract and recovered successor direction, not a Forge design or deployed-state assertion. See [API endpoints](../api-endpoints.md#get-v1air-qualitycurrent) for the client wire contract, [observability](../operations/observability.md#airnow-dependency-visibility) for dependency evidence and [Arcus ecosystem responsibilities](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) for cross-system ownership.

## Acquisition and geographic semantics

The API serves GET /v1/air-quality/current and its Signal-only /api alias. The client supplies a decimal signed Int64 H3 cell, not raw latitude/longitude. On a cache miss the configured provider resolves a valid H3 cell to its centroid using the shared H3 resolver (no explicit resolution-8 restriction in this path). Missing or noninteger h3 returns 400; invalid H3 fails resolution when the provider is enabled. Disabled configuration returns unavailable without resolving the cell.

Acquisition is request-driven: no scheduled AQI ingestion, durable observation catalog or notification delivery. The application configures a provider using the trimmed AIRNOW_API_KEY; missing or blank key selects an unavailable provider rather than blocking startup. The API owns the request path and reports its configuration; the worker reads dependency status for operational visibility. Compose supplies the key to the API service. Keep provider credentials server-side.

The AirNow client issues an HTTPS GET to /aq/observation/current/ziplatlong/ with format=application/json, centroid latitude and longitude, distance=25 and API_KEY. Accept application/json; require a 2xx response with body data decoding as an observation array. The distance value is current provider integration policy, not a guarantee that every returned monitor lies within that radius. The H3 centroid identifies query context, not the location of a measurement. Do not represent a nearby provider observation as an exact measurement within the requested cell. Signal does not persist individual AQI observations or raw client coordinates in this path; the in-memory cache is H3-keyed, and operational status contains no location. The upstream receives centroid coordinates; do not claim that no geographic information leaves the service.

## Normalization and observation quality

AirNow's NowCast fields and legacy aliases are accepted at the provider boundary: dateObserved/DateObserved, hourObserved/HourObserved, localTimeZone/LocalTimeZone, parameterName/ParameterName, nowcastAQI/AQI. Date is required as a string; hour accepts an integer or the integer portion before a colon in a string. Missing or undecodable required fields can fail decoding of the entire array rather than just discard one observation. Optional pollutant/AQI/timezone fields tolerate absent or incompatible values and try the supported aliases; malformed structured Category may fail decoding. Provider-specific field compatibility is not a client requirement.

For each decoded observation, require a nonnegative integer AQI and a parseable observation time, with hour 0–23. The normalizer uses a Gregorian date formatter with POSIX locale, provider timezone identifier or abbreviation, and GMT fallback when neither resolves. Select the maximum usable AQI across returned observations, not a mean or a calculated AQI. Preserve the category and pollutant of the selected observation: structured Category.Number/Name takes precedence over aqiCategoryName (name only); trim pollutant whitespace. Missing category/pollutant remains optional. The returned observedAt is the selected observation time, not request time or cache time. sourceIdentifier is airnow. No usable observation means unavailable, never fabricated zero.

Current limitations: no maximum observation age or future-time check; observations may represent different times/monitors. No additional recency or pollutant tie-break for equal AQI is specified. Missing/unrecognized timezone falls back to GMT and can misstate local observation time. No independent AQI category derivation or upper-bound validation. These describe the source, not scientific validation of every provider value. The timestamp and category remain provider evidence; the backend does not calculate AQI from pollutant concentrations.

## Caching, resilience and failure boundaries

The provider uses an actor-isolated process-local cache keyed by H3 cell. The fixed configured lifetime is 45 minutes from request start (not observation time or fetch completion). A hit requires expiresAt strictly later than lookup time and does not extend TTL. Capacity is 1,000 entries, least-recently-accessed eviction on overflow, with expired-entry filtering every 64 cache operations. Restart discards cached responses. Cache freshness is not measurement freshness.

| Result | Public behavior | Cache / operational evidence |
| --- | --- | --- |
| Usable observation | 200 normalized response | Cache response; usableAQI outcome. |
| Successfully decoded array, no usable observation | 503 | Cache negative result for same TTL; noUsableObservation outcome. |
| HTTP non-2xx (including 429/503), missing body or array decode failure | 503 | No successful cache entry; distinct HTTP/missing-data/decode outcome. |
| Transport failure | 503 | No successful cache entry; transportFailure outcome. |
| Invalid upstream URL / disabled provider | 503 | No cache entry; invalidRequest/disabled with no upstream attempt. |
| CancellationError | Propagates | No new cache entry or fetch-outcome record on this cancellation path. |
| Cache hit (including negative hit) | 200 or 503 according to stored value | No new upstream attempt or health record. |

AirNow passes no AQI-specific timeout to the shared HTTP client. The configured Vapor client retries classified transient transport failures up to four total attempts, with delays 5/10/15 seconds before subsequent attempts. Returned HTTP statuses are not retried by this path; no AQI-specific Retry-After handling, circuit breaker or rate-limit backoff. Dependency timing/outcome describes the logical fetch, not each underlying transport attempt.

Cache isolation does not coalesce in-flight misses: concurrent requests for the same cell can independently query upstream, and overlapping completions can replace the same cache entry. No expired-cache fallback, distributed cache or proactive refresh. Errors are not equivalent to successful empty data. Do not infer an upstream quota guarantee from the cache bound.

## Operational evidence and privacy

[AirNow dependency visibility](../operations/observability.md#airnow-dependency-visibility) owns the completion-order health classification, watermarks, sustained-failure threshold, dashboard refresh and persistence rules. HTTP success, usable observations, cache hits and real dependency failures are distinct evidence. Latest usable AQI completion is not a measurement freshness guarantee. Configuration/idle time must not be mistaken for upstream attempts. The operational record is a singleton, not an observation history or geographic health map.

Recorder persistence failure warns without changing the public AQI outcome. The AirNow client and shared HTTP retry logging omit the query string; the recorder deliberately avoids downstream errors/URLs that could contain the API key. Preserve those safeguards and redact credential-bearing query strings and centroid data in any successor instrumentation, including HTTP traces. This is source evidence, not an audit of all deployed logging or third-party behavior.

## Successor direction (owner-approved)

Preserve H3-based client requests, server-owned geographic resolution, provider credential isolation, actual observation provenance, maximum usable AQI selection with its category/pollutant, explicit unavailable state, bounded geographically keyed caching and distinction between a successful empty result and failed acquisition. Keep AQI calculation with the provider. Request-driven acquisition is the initial baseline; no distributed cache or proactive ingestion initially unless actual demand or quota constraints justify reconsideration.

Reevaluate AirNow/provider selection, search distance and geographic granularity, observation age/future-time acceptance, timezone ambiguity and deterministic equal-AQI selection. Evaluate request coalescing, provider-specific rate-limit/resilience policy, explicit deadlines and bounded stale-if-error only with accurate observation age communicated to SkyAware. Never silently label stale observations current. Exact cache implementation/capacity/TTL, transport and persistence choices remain Forge-owned design decisions. OpenTelemetry is the agreed instrumentation direction; preserve distinct health evidence without reproducing the singleton storage or current dashboard derivation. No new provider, freshness threshold, stale response wire change, migration, deployment or ownership transfer is approved by this document.

## Implementation and regression evidence

- [Controller](../../Sources/App/Controllers/AirQualityController.swift), [configuration](../../Sources/App/AirQuality/AirQualityConfiguration.swift), [application wiring](../../Sources/App/configure.swift), [Compose](../../docker-compose.yml), [H3 resolver](../../Sources/App/StormSetup/H3CellResolver.swift), [AirNow client](../../Sources/App/AirQuality/AirNowClient.swift), [decoder](../../Sources/App/AirQuality/AirNowObservation.swift), [provider/normalizer/cache](../../Sources/App/AirQuality/AirQualityProvider.swift), [shared HTTP client](../../Sources/App/Infrastructure/Networking/HTTPDataDownloader.swift), [pinned wire DTO](https://github.com/justinrooks/ArcusCore/blob/4b8cd2db056cbda14303d6165bf9b73bea4d48c6/Sources/ArcusCore/AirQualityCurrentResponse.swift).
- [AirQualityTests](../../Tests/AppTests/AirQualityTests.swift): airNowClientPreservesRequestAndResponseContract, observationsDecode, highestAQIWins, invalidObservationsAreDiscarded, upstreamAirNowFailuresNormalizeToUnavailable, cacheReclaimsExpiredEntries, cacheBoundsChurnAndPreservesHits and cacheConcurrentAccessRemainsBounded.
- [AirNowDependencyTests](../../Tests/AppTests/AirNowDependencyTests.swift): outcomes, unavailable, classification, delayedSuccess, tiedOutcomes, compatibilityAndRendering and persistenceAndSnapshot. Preserve actual outcome distinctions, cancellation, cache hit behavior, bounded churn, completion ordering and recovery evidence.

Source and representative regression assertions reviewed; no new tests, live upstream request, production observation, quota verification or deployed logging audit performed.
