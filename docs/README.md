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
| [HRRR pressure profiles](hrrr-pressure-profile.md) | Source selection, validated acquisition, exact-cycle terrain-aware profile construction, warming, caching and recovery. |

Verify current behavior against source and tests. Existing documents may require reconciliation; historical plans do not override implemented contracts or accepted decisions.

## Operation and verification

- [Deployment and recovery](operations/deployment-and-recovery.md): Signal release safeguards, worker maintenance and successor operational principles.
- [Observability](operations/observability.md): current dashboard and metric semantics, diagnostic security and Forge OpenTelemetry direction.
- [Repository README](../README.md): local setup, configuration, and release overview.
- [Agent guide](../AGENTS.md): local working agreements, build/test safeguards, and context discovery.
- [Release skill](../.agents/skills/arcus-signal-release/SKILL.md): authorized deployment, backup, verification, and recovery safeguards.
- [NWS ingestion replay](replay-ingest-runbook.md): replay procedures.
- [Meso notification test runbook](meso-notification-test-runbook.md): controlled notification verification.
- [SQL queries](Sql/): operational and diagnostic queries; verify applicability before execution.
- [Postman collection](postman/arcus-signal.postman_collection.json): historical/manual examples; verify against the current API reference before use.
- [Audits](audits/): quality, regression, and historical review evidence; not a current contract.
- [Release notes](../release/CHANGELOG.md): version history.

## Historical and recovery evidence

[Epics and stories](epics-stories.md), [planning records](plans/), [earlier design plans](superpowers/plans/), [event cleanup proposal](event-cleanup-strategy.md), [journal](../Journal.md), and [lessons](../tasks/lessons.md) are supporting evidence for recovering rationale, acceptance semantics, and operational lessons. Do not treat historical proposals, progress statements, or obsolete mechanisms as current requirements without verification.

GitHub issues and pull requests own implementation scope, execution history, and validation evidence. Source and tests establish implementation evidence; they do not independently establish live production behavior.

Keep Signal-owned contracts and operational knowledge here, and link to shared knowledge in Prompt_Fu. Successor planning may reference Signal's recovered behavior without prescribing Forge's implementation or asserting an ownership transfer.
