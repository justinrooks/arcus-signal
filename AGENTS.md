# Arcus Signal Agent Guide

## Repository Context

Arcus Signal is the legacy/deprecated Vapor backend supporting SkyAware's weather intelligence and location-aware notification delivery. Arcus Forge is its strategic successor. Signal's deprecation does not relax its correctness, security, or operational requirements. Do not assume that migration, cutover, or retirement has occurred.

## Knowledge Discovery

- Start with [Prompt_Fu's knowledge index](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/README.md) for shared guidance and applicable capabilities, and [engineering principles](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/engineering.md) for engineering decisions.
- Consult the [Arcus ecosystem documentation](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md) for cross-system responsibilities, vocabulary, and integration boundaries.
- Start with the [Signal documentation index](docs/README.md) for Signal-owned architecture, specifications, API contracts, domain invariants, and operational procedures. Read the relevant documents, not the entire collection.
- [Architecture](docs/architecture.md) describes the living implementation contracts, including pipeline flow, database invariants, notification composition, queue lanes, and concurrency caps. Verify consequential claims against source and tests. Consult issues and pull requests for accepted decisions, rationale, and regression evidence.
- [Historical epics and stories](docs/epics-stories.md) and planning records are supporting evidence, not current specifications. Do not treat their stored-payload, retry, or exactly-once language as the production contract.

Prompt_Fu owns shared context; Signal owns its local specifications and implementation knowledge. Link across these layers instead of duplicating guidance. Forge may consume Signal's recovery evidence without transferring ownership prematurely.

## Local Engineering Invariants

- Default to official Vapor documentation and Vapor best practices for feature work, architecture changes, and operational behavior.
- Keep the two runtime roles separate: thin entrypoints in `Sources/Run` and `Sources/RunWorker`, shared wiring in `Sources/App`. Use protocol-based services for dependency injection and testability (for example, `NWSIngestService`).
- Only `RunWorker` starts queue consumers and scheduled ingestion. Its HTTP listener serves health only. The API never sends APNs directly; targeting writes durable outbox intents, and delivery remains worker-owned.
- Prefer idempotent jobs, database-enforced uniqueness, and start/end/error logging. Preserve the per-installation, at-most-one ledger claim boundary and compose candidate-specific notification copy after a successful claim, at send time.
- Do not introduce server-side latitude/longitude storage unless explicitly requested.
- Keep environment-driven configuration explicit. Missing `REDIS_URL` or `DATABASE_URL` fails startup outside development/testing. Development/testing may use local Redis and Postgres fallbacks with warnings. See [README](README.md) for configuration and queue tuning defaults.
- Keep the API/worker split, Vapor Queues with Redis, and Fluent/PostgreSQL persistence consistent with the [architecture](docs/architecture.md). Use an explicit Compose image tag.

## Implementation Slice Boundaries

For Vapor server work, prefer slices around one of:

- One route behavior.
- One service method.
- One DTO or decoding path.
- One persistence query/model interaction.
- One notification/update workflow.
- One parser/classifier/scoring behavior.
- One focused test suite.

Stop before mixing route changes, persistence changes, notification behavior, and refactors in the same pass unless explicitly requested.

## Build and Test

### SwiftPM

```bash
swift build
swift run Run serve --hostname 0.0.0.0 --port 8080
swift run RunWorker serve --hostname 0.0.0.0 --port 8081
swift test
```

For broad database-backed validation, point `DATABASE_NAME` or `DATABASE_URL` at a dedicated test database and run `tools/test_lane.sh --full --no-parallel`. Avoid using the shared default `arcus_signal` database for concurrent or repeated full-suite runs. For production bootstrap regressions, satisfy earlier fail-fast prerequisites so the test reaches the intended gate. Timeout tests must exercise the real blocked resource or continuation, not only a cancellation-cooperative sleep. Validate Swift concurrency and native dependencies in the Linux/Docker toolchain as well as the local Apple toolchain; serialize descriptor lifecycle with reads and prefer actor isolation over unchecked sendability. If a test lane stalls, treat it as incomplete, preserve its logs, and inspect PostgreSQL activity (queries and locks) before attributing the stall to a particular test. If PostgreSQL activity cannot be inspected, report that as a diagnostic limitation.

### Docker Compose

```bash
ARCUS_SIGNAL_IMAGE_TAG=development docker compose up --build
```

Expected ports:

- API: `8080`
- Worker health: `8081`
- Redis: `6379`
- Postgres: `5432`

## Docker Runtime Dependencies

- When adding a Swift import or package that uses a native shared library,
  update the final runtime stage of `Dockerfile` with the required OS package.
  `--static-swift-stdlib` does not make the entire executable self-contained.
- `FoundationXML` requires the runtime package `libxml2`
  (`libxml2.so.2`). Keep it installed while SPC parsing uses FoundationXML.
- For dependency changes, inspect `ldd` output for both `Run` and `RunWorker`
  inside the final runtime image and confirm no libraries are reported as
  `not found`. Verify executable startup in that image; success in the Swift
  build image alone is insufficient.

<!-- trail:start -->
## Trail — repo context graph

This repo is indexed in `graft/`: small linked markdown nodes that explain each
system and carry exact file:line spans, kept in sync with the code through git.

For ANY task here — understanding how something works, finding where code lives,
or scoping a change — get context from the graph before grepping or opening
source files. Re-ask freely (it's cheap) and reuse literal identifiers you
already have (symbol, error string, file name) as the query. New to this repo?
Run `trail map` first — a token-budgeted orientation (dir clusters, hubs,
hotspots), no LLM, no key.

- Run `trail ask "<your question>" --source` → ranked nodes with the relevant
  code spans inlined (each hit's ≤8-line crux by default; `--full` for whole
  definitions when the crux isn't enough). Match the tool to the task shape:
  for understanding or editing, the top node IS the answer — cite its
  `covers:` file:line spans and edit straight from `--source`. For
  exhaustive tasks ("every occurrence / every caller of this pattern"), ranked
  results are top-N, not complete — run `trail grep "<literal>"` instead
  (exhaustive over indexed files, grouped by enclosing symbol), falling back
  to raw `grep -rn` only for unindexed files.
- `trail skeleton <file>` → every definition's signature + span, ~10× cheaper
  than reading the file; use it to skim an API surface.
- `trail callers <symbol>` gives precomputed, exact edges — who calls this.
  Add `--direction out` for what it calls, or `--depth N` to walk
  transitively for the full blast radius. For structural questions, skip
  ranking and use this directly.
- Or browse: `graft/INDEX.md` lists every node; follow the links.
- Monorepos and folders of multiple repos rank fairly across sub-projects —
  hits carry `[scope/]` labels naming which one they're from. Narrow with
  `trail ask "<task>" --in <scope>/` once you know where you're working.

If a returned span is truncated ("+N more lines"), open the file at that exact
range before finalizing. Only open source files when a node genuinely lacks a
needed detail, and then at the exact file:line the node points to — never
re-read whole files.

After big code changes, refresh the graph with `trail build` (deterministic,
no API key, $0).
<!-- trail:end -->
