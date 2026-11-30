# Signal Documentation

Signal is the legacy/deprecated Arcus backend. Its local specifications remain authoritative for its existing responsibilities until explicit ownership transfer. Use this index to find the relevant knowledge rather than loading every document.

## Shared context

- [Prompt_Fu knowledge index](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/README.md): shared engineering guidance and capability discovery.
- [Engineering principles](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/engineering.md): shared engineering judgment.
- [Arcus ecosystem](https://github.com/justinrooks/Prompt_Fu/blob/main/docs/arcus/README.md): cross-system responsibilities and integration boundaries.

## Signal-owned specifications

| Document | Scope |
| --- | --- |
| [Architecture](architecture.md) | Runtime roles, persistence, processing, delivery, and implementation invariants. |
| [API endpoints](api-endpoints.md) | Current client baseline, wire compatibility, acceptance, legacy and operator/development routes. |
| [Installation identity, consent and presence](device-enrollment.md) | Identity, credential authority, monotonic consent, revocation fencing, geographic evidence, freshness, downstream enforcement, and recovery safeguards. |
| [NWS alert identity, lifecycle and coverage](architecture/alert-lifecycle.md) | Series and revision identity, convergence, acceptance, terminal visibility, geographic coverage policy and consistency. |
| [Notification targeting and reconciliation](architecture/notification-targeting.md) | Shared matching, meaningful presence transitions, durable reconciliation, current-state discovery and delivery convergence. |
| [Notification delivery and recovery](architecture/notification-delivery.md) | Subject identity, ledger authority, durable handoff, composition, APNs outcomes, retry ownership and ambiguity. |
| [SPC mesoscale discussions](architecture/mesoscale-discussions.md) | Canonical snapshots, coverage, bidirectional detection, ownership, recovery and synthetic testing. |
| [Storm Setup](architecture/storm-setup.md) | Atmospheric evidence, Anvil integration, canonical ingredients, viability interpretation and confidence. |
| [Current air quality](architecture/air-quality.md) | AirNow acquisition, geographic semantics, observation quality, caching, resilience and successor considerations. |
| [HRRR pressure profiles](hrrr-pressure-profile.md) | Source selection, validated acquisition, exact-cycle terrain-aware profile construction, warming, caching and recovery. |

Verify consequential behavior against current source and tests. Historical plans do not override implemented contracts or accepted decisions.

## Operation and verification

- [Deployment and recovery](operations/deployment-and-recovery.md): Signal release safeguards, worker maintenance and successor operational principles.
- [Observability](operations/observability.md): current dashboard and metric semantics, diagnostic security and Forge OpenTelemetry direction.
- [Repository README](../README.md): local setup, configuration, and release overview.
- [Agent guide](../AGENTS.md): local working agreements, build/test safeguards, and context discovery.
- [Release skill](../.agents/skills/arcus-signal-release/SKILL.md): authorized deployment, backup, verification, and recovery safeguards.
- [NWS ingestion replay](replay-ingest-runbook.md): replay procedures.
- [Meso notification test runbook](meso-notification-test-runbook.md): controlled notification verification.
- [SQL diagnostic guide](Sql/README.md): scoped read-only diagnostics and historical script dispositions.
- [Postman examples](api-endpoints.md#postman-collection): retained native/exported collections; incomplete legacy coverage.
- [Audits](audits/): quality, regression, and historical review evidence; not a current contract.
- [Release notes](../release/CHANGELOG.md): version history.

## Historical and recovery evidence

Archived in place, with original contents retained:

- [Planning campaigns](plans/) and [earlier implementation plans](superpowers/plans/): historical design rationale, decisions and regression evidence; not active agent instructions or progress trackers.
- [Original epics and stories](epics-stories.md), [event cleanup proposal](event-cleanup-strategy.md), [architecture recovery audit](audits/architecture-recovery-audit.md): earlier designs and point-in-time assessment.
- [Journal](../Journal.md) and [former lesson log](../tasks/lessons.md): development history. Enduring local lessons are in the current specifications and agent guide.

Recurring [weekly bug scans](audits/weekly-bug-scan.md) and [test-gap audits](audits/weekly-test-gap-audit.md) remain intact. Verify individual findings against the current ref; historical annotations are not proof of current defect status.

GitHub issues and pull requests own implementation scope, execution history, and validation evidence. Source and tests establish implementation evidence; they do not independently establish live production behavior. Closed implementation campaigns do not establish scientific calibration, production cutover or resolution of separate open issues. The original external Obsidian feature briefs were unavailable during recovery; no claim of complete original product-intent verification.

Keep Signal-owned contracts and operational knowledge here, and link to shared knowledge in Prompt_Fu. Successor planning may reference Signal's recovered behavior without prescribing Forge's implementation or asserting an ownership transfer.
