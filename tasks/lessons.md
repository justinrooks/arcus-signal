# Lessons

> **ARCHIVED: historical evidence, not active guidance.** Enduring lessons are consolidated in current local guidance. This is not an active lesson-log workflow. Current authority: [local agent guide](../AGENTS.md), [HRRR profile](../docs/hrrr-pressure-profile.md), [Storm Setup](../docs/architecture/storm-setup.md) and [deployment safeguards](../docs/operations/deployment-and-recovery.md). Original text below is retained for rationale and evidence, including historical status labels, paths, commands and checklists. Do not resume this campaign or execute its instructions from this record; consult current GitHub issues and applicable guidance. Archival does not close issues or establish deployment.


- Storm Setup must use signed `Int64` H3 cells end-to-end because the rest of the server already stores and reasons about H3 that way.
- Do not introduce string or hex H3 identifiers in the contract unless the feature explicitly needs a presentation-only layer.
- When a user corrects a finished slice, update the lesson log immediately so the next issue does not repeat the same mismatch.
- Production bootstrap tests must set every earlier fail-fast prerequisite explicitly, or the assertion will drift to the wrong config gate and stop proving the intended behavior.
- For one-value handoffs, prefer threading the value through the existing explicit call boundary over ambient state or a broader request-shape rewrite. If the bug is "missing input," do not solve it by inventing a new pipeline.
- When a provider intentionally shifts HRRR pressure candidates before lookup, tests must derive their expected lookup keys from the same shifted helper. Comparing against the unshifted surface candidate just hides the bug behind a broken assertion.
- If the warmed pressure-key mapping changes in one consumer, audit the other consumer paths that use `PressureArtifactCatalogLookupProviding` immediately. Preview and dashboard code can drift independently even when they share the same catalog service.
- For Docker cache storage, keep the host bind-source path separate from the container runtime path. Verify the resolved environment and mount first; prefer matching ownership and `0770` over using `0777` to mask a path that was never mounted.
- For the production Storm Setup contract, preserve `AnvilAnalyzeProfileResponse` only; keep Anvil request/profile-preview debug envelopes on the dev diagnostics endpoint unless a story explicitly promotes them.
- When reading an audit, treat its implementation-status annotations as historical evidence, not proof that adjacent current-state defects are resolved; re-check every claimed open or closed mechanism directly in current code.
- When a discovered defect is a tiny, understood correction inside the active review unit, present the scope exception clearly but do not force a separate issue/session workflow unless the behavioral risk actually warrants that overhead.
- Timeout regression tests must exercise the actual blocked resource or continuation; a cancellation-cooperative `Task.sleep` stub can pass before the fix and provide no evidence for a pipe-lifecycle bug.
- File-descriptor lifecycle operations belong to the same serialized ownership boundary as reads; a separate state lock cannot make handler installation, cancellation, and close atomic.
- Validate Swift concurrency changes in the repository's Linux/Docker toolchain as well as the local Apple toolchain; stricter Swift 6 sendability diagnostics can reject a build that passes locally.
- Prefer actor isolation for non-Sendable descriptor owners before reaching for `@unchecked Sendable`.
