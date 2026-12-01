# Storm Setup: atmospheric evidence and tornado viability

Signal owns existing HRRR acquisition, profile preparation, Anvil integration, evidence acceptance and environmental interpretation. Anvil owns scientific computation and methodology; SkyAware owns presentation. See the [Arcus ecosystem](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) for cross-system responsibilities. The owner confirmed the intended successor boundary: Forge acquires and prepares GRIB data, Anvil computes profile diagnostics. This is direction for future planning, not an assertion of migration or transfer.

## Request and response composition

GET /v1/storm-setup/current (and /api alias) accepts a signed Int64 H3 cell, resolves its valid cell centroid internally and uses model-derived evidence rather than raw user coordinates. Signal does not require resolution 8 in this resolver. The API installs its dependency graph once; background pressure preparation belongs to the worker. See [HRRR acquisition and profile construction](../hrrr-pressure-profile.md) for source identity, field sets, exact-cycle surface row, terrain filtering, and validated artifact recovery.

The provider evaluates surface candidates in order for the requested valid time, using the first usable sampled snapshot. At least one recognizable normalized ingredient is necessary; absence of all ingredients causes candidate failure, not fabricated zero values. Surface work may use a cached snapshot. Resolve current Anvil evidence after selecting usable surface evidence, including on cache hits. Cache-write failure warns without discarding usable evidence; cancellation propagates instead of trying another source.

| Response component | Meaning |
| --- | --- |
| setup | H3, centroid, source, surface elevation and freshness. |
| ingredients | Canonical ingredients and distinct raw model diagnostics. |
| profileAnalysis | Exact-valid-time accepted Anvil response, otherwise absent. |
| tornadoViability | Environmental support, realization, confidence, limiting factors and explanation. |

No usable surface candidate fails the request; missing Anvil analysis does not by itself discard usable surface evidence. Exact wire and error compatibility belong to [API endpoints](../api-endpoints.md).

## Anvil integration and evidence acceptance

The analysis provider obtains a prepared profile from its preview provider and calls Anvil's [POST /api/v1/analyze-profile](https://github.com/justinrooks/arcus-anvil/blob/main/docs/api-contract.md) using JSON with ISO-8601 dates. Signal's client appends `v1/analyze-profile` to its configured base URL; direct Anvil access requires that base to include `/api`. Preserve this distinction when configuring the client or implementing its Forge successor. One attempt with configured timeout is deliberate: ambiguous transport failure must not automatically repeat expensive upstream compute. Require successful HTTP status and a nonempty decodable response. Transport/status/decode errors, timeout, missing configuration and unusable profile have distinct diagnostic classifications. Cancellation propagates; other analysis failures degrade the composed surface assessment. Standalone preview/analysis errors are not equivalent to failure of Storm Setup as a whole.

Temporal alignment and scientific completeness are independent:

| Evidence | Acceptance |
| --- | --- |
| Request and debug valid times agree with selected surface valid time | Exact; may supply canonical ingredients and public profileAnalysis. |
| Request/debug times agree, older than selected surface, recognized stale warning | Degraded supporting evidence only; omit public profileAnalysis and do not replace canonical ingredients. |
| Older without explicit stale fallback, future, or request/debug mismatch | Unavailable. |
| Missing selected surface valid time or analysis failure | Unavailable. |

The catalog selects bounded stale evidence (default two hours relative to target valid time); the downstream evidence policy recognizes the debug warning prefix "Pressure artifact stale fallback selected:". The latter compares valid times and recognizes the marker, not a second independent age-limit check. Same valid time can come from different model cycles; exact-cycle matching is required *within the constructed Anvil profile* (its own surface row and pressure artifact). Do not conflate these two acceptance boundaries.

Evidence quality is degraded if effective layer status is not found, storm motion status is not computed, profile level count is below five, any quality/stale warnings exist, or no SCP/STP/SHIP support metric exists. An exact artifact can still have degraded quality. Preserve missing metrics as absent.

### Canonical ingredient policy

When timing is exact, the following mapping is applied; otherwise retain the sampled surface baseline. Raw diagnostics remain separately available. Fallback means the corresponding available native diagnostic, not synthesizing an unsupported value.

| Canonical field | Current composition |
| --- | --- |
| SB/ML/MU CAPE, 3CAPE, 0–3 km lapse rate, 0–1/0–3 km SRH, effective SRH, SCP, fixed/effective STP | Prefer Anvil; corresponding native diagnostic fallback. |
| MLCIN, MLLCL (m AGL), SHIP | Anvil only in exact composition; no native fallback. |
| Effective bulk shear | Anvil m/s and knots conversion (1.9438444924406); absent remains absent. |
| Bunkers right motion | Anvil direction-toward degrees and speed knots; absent remains absent. |
| DCAPE, temperature/dewpoint spread, LCL/LFC separation, 700–500 mb lapse rate, fixed-layer shear | Native diagnostic if available. |
| Effective layer, storm motion | Anvil structured evidence. |
| 2 m temperature/dewpoint, surface pressure, 10 m wind, left motion, storm-relative/mean wind, internal diagnostics | Not populated in exact canonical projection; raw diagnostics separate. |

Do not equate surface parcel condensation height with mixed-layer LCL. Preserve parcel definitions and units across computation and display. The raw GRIB normalizer recognizes field and level pairs, not arbitrary similarly named metrics: surface/90–0 mb/255–0 mb/0–3000 m CAPE, 90–0 mb CIN, 2 m TMP/DPT, low-level HLCY, 0–6 km shear components, surface HGT separately. Wind magnitude requires both components; temperature/dewpoint spread uses a delta conversion (K difference × 1.8), not absolute-temperature conversion. Requested fields need not all exist in a particular subset. See [field map](../../Sources/App/StormSetup/GribInventoryFieldMap.swift) and [normalizer](../../Sources/App/StormSetup/TornadoIngredientNormalizer.swift).

## Tornado viability interpretation

This is a localized environmental capability diagnosis, not a tornado probability, prediction, warning, or observation that storms exist. Separate storm viability (instability/moisture), supercell viability (instability/deep shear/SCP), low-level rotation, low-level stretching, cloud-base efficiency, tornado efficiency, initiation/realization, primary failure mode and confidence. Favorable ingredients do not establish actual storm initiation or storm mode. Trend and storm mode remain unknown.

Rotation prefers 0–1 km SRH, then effective SRH, then 0–3 km SRH. Stretching uses 0–3 km CAPE. Tornado efficiency conservatively combines rotation, stretching and cloud-base efficiency using the minimum of supplied supports; rotation alone cannot exceed conditional when other supports are absent. The combined storm/supercell viability uses the minimum of supplied supports, including explicit unknown values. Composite confirmation uses the minimum of SCP and tornado composite support. STP effective/CIN takes precedence over fixed STP. High SCP is not strong tornado composite evidence; SHIP is hail evidence, not tornado support.

### Current threshold baseline

Current rules version is tornado-ingredient-v2. The table records implemented ordinal bands, not calibrated scientific probabilities. For increasing metrics, cutoffs are the lower inclusive bounds of conditional, supportive and strong respectively; below the first cutoff is weak. Missing inputs are unknown, not zero.

| Metric | Conditional | Supportive | Strong |
| --- | ---: | ---: | ---: |
| Instability (max ML/MU CAPE, SB fallback; J/kg) | 1000 | 2000 | 2500 |
| Deep shear (effective m/s converted to kt, else max effective/fixed 0–6 km kt) | 30 | 35 | 50 |
| 0–1 km SRH (m²/s²) | 100 | 150 | 200 |
| Effective SRH (m²/s²) | 100 | 200 | 300 |
| 0–3 km SRH (m²/s²) | 150 | 250 | 350 |
| 0–3 km CAPE (J/kg) | 25 | 75 | 150 |
| SCP | 0.5 | 1.5 | 3 |
| STP effective preferred, fixed fallback | 0.5 | 1.25 | 2.5 |
| CIN (J/kg; less negative is more favorable) | -150 | -75 | -25 |

MLLCL moisture/cloud-base support uses strictly below 800 m = strong, below 1000 = supportive, below 1500 = conditional, otherwise weak. Without MLLCL the temperature/dewpoint spread proxy is used: moisture score bands below 8/12/18 °F are 1/.75/.45; cloud-base bands below 8/15/22 °F are 1/.75/.45; otherwise 0. Score thresholds .25/.5/.75 map to conditional/supportive/strong, so both proxy bands with score 1 or .75 are strong and .45 is conditional. This is a proxy, not a computed MLLCL.

The separate Anvil evidence bands use SCP and STP cutoffs above (STP evidence takes strongest available fixed/CIN band); SHIP cutoffs are .5/1/2. SHIP cannot adjust tornado confidence/viability by itself. This evidence adapter is distinct from the canonical effective-first STP diagnosis.

Overall uses at least four known pillars among instability, deep shear, rotation, stretching, cloud-base efficiency, SCP and tornado composite. Fewer gives unknown; weak instability, deep shear or cloud base gates overall weak. Strong requires all six assessment supports (instability, deep shear, tornado efficiency, cloud base, SCP and STP) at least supportive and at least three strong. Conditional branches then account for inhibition, composite mismatch, limited tornado efficiency or less supportive instability/shear. Supportive requires supportive instability, shear, efficiency and cloud base. Remaining cases fall back to conditional if instability and shear are at least conditional, else weak. The [ordered interpreter branches](../../Sources/App/StormSetup/TornadoIngredientInterpreter.swift) remain the exact executable baseline; do not infer behavior from a weighted average.

Realization is separately blocked by strong cap (CIN <= -150), conditional for moderate inhibition limiter (CIN < -75 but > -150) or fixed/effective STP disagreement (fixed >= 1.5 and effective + .5 < fixed). The CIN support band and limiter differ at exactly -150; preserve the distinction in comparisons. Weak environment is blocked, unknown is unknown, other branches combine overall/efficiency/inhibition. Limiting reasons distinguish weak instability, shear, rotation, stretching, elevated cloud bases, poor moisture, weak organization, missing storm mode and composite disagreement. Strong cap takes precedence as failure mode, then STP disagreement, conditional initiation, weak organization, weak stretching, missing storm mode, then other diagnosed limiting factors. Summary and drivers describe environmental capability and limits rather than predicting tornadoes.

### Confidence and evidence composition

Baseline confidence is degraded with degraded freshness or <=2 known pillars, low for 3, moderate for 4, high for 5 or more. Available supporting SCP/STP evidence can raise confidence; weak/conditional composite evidence lowers it to low. Degraded/unavailable analysis explicitly sets low confidence and adds explanatory text. Anvil evidence without tornado-relevant metrics does not raise confidence. A nil evidence argument preserves baseline (distinct from explicit unavailable evidence).

The interpreter alone has an evidence-adjusted overall path, but the current response composer takes its baseline overall/realization/failure-mode classification from canonical-or-surface ingredients and applies only evidence-adjusted confidence and summary. This prevents double boosting the same Anvil-backed values; stale evidence never supplies current canonical metrics. Do not reproduce the isolated interpreter's overall adjustment as the public response contract.

Thresholds and confidence are heuristic, not empirically calibrated. In particular weak-CAPE gating needs deliberate evaluation in low-CAPE/high-shear regimes; [#358](https://github.com/justinrooks/arcus-signal/issues/358) records this research question. Preserve the behavioral baseline and fixtures, not a claim that thresholds are definitive. Scientific changes require explicit review rather than silently modifying policy during migration. The broader [scientific validation research #353](https://github.com/justinrooks/arcus-signal/issues/353) and [parcel identity fixture correction #363](https://github.com/justinrooks/arcus-signal/issues/363) remain open at recovery review. Completion of implementation epics does not establish empirical validity.

## Successor considerations

Owner-confirmed requirements: preserve the acquisition/preparation versus computation split, actual model-derived surface conditions and terrain-aware profile construction, including below-ground filtering. Preserve evidence provenance, parcel-specific definitions, explicit missing values, temporal acceptance, conservative interpretation and separation of diagnosis from prediction. Preserve current threshold/fixture baseline for deliberate scientific refinement. Exact transport, cache technologies, source policies and threshold tuning may be reconsidered. Anvil methodology remains in Anvil; Signal specification remains local until ownership explicitly transfers. No Forge implementation, migration or deployment is asserted.

## Implementation and regression evidence

- [Provider](../../Sources/App/StormSetup/StormSetupProvider.swift), [API dependency composition](../../Sources/App/StormSetup/APIDependencyComposition.swift), [provider tests](../../Tests/AppTests/StormSetupProviderTests.swift): surface fallback, cache hit refreshing Anvil, cache-write failure, cancellation, exact/stale/mismatch, missing mixed-layer values, response composition.
- [Anvil client](../../Sources/App/StormSetup/AnvilProfileClient.swift), [analysis provider](../../Sources/App/StormSetup/AnvilProfileAnalysisProvider.swift), [client tests](../../Tests/AppTests/AnvilProfileClientTests.swift), [analysis provider tests](../../Tests/AppTests/AnvilProfileAnalysisProviderTests.swift): single-attempt transport and error classification.
- [Evidence policy](../../Sources/App/StormSetup/StormSetupAnvilEvidencePolicy.swift), [evidence model](../../Sources/App/StormSetup/AnvilIngredientEvidence.swift), [timing tests](../../Tests/AppTests/StormSetupAnvilEvidencePolicyTests.swift), [evidence tests](../../Tests/AppTests/AnvilIngredientEvidenceTests.swift): exact, stale marker, missing/mismatched/future timing and quality.
- [Interpreter](../../Sources/App/StormSetup/TornadoIngredientInterpreter.swift), [interpreter tests](../../Tests/AppTests/TornadoIngredientInterpreterTests.swift), [response DTO tests](../../Tests/AppTests/StormSetupCurrentResponseDTOTests.swift), [normalization tests](../../Tests/AppTests/StormSetupIngredientNormalizationTests.swift): threshold boundaries, parcel identity, 0–1 km SRH preference, weak stretching, cap and STP disagreement, unknown mode, SCP/STP separation, SHIP-only evidence, stale freshness, no double boost and non-predictive wording.
- [Historical redesign rationale](../plans/tornado-viability-interpreter-redesign.md) explains why the flat composite model was split; its historical before/after proposal is not the current contract.

Source and regression assertions inspected; tests not executed. No live NOAA/Anvil requests, production latency verification or independent scientific validation performed.
