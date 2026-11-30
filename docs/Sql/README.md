# Signal SQL diagnostics

These are narrow manual inspection examples for the existing Signal schema, not business-state authorities or an executable migration/test suite. Prefer a read-only database role or a read-only transaction, verify the target database and current schema, bind example parameters before running, and keep results private. Queries intentionally omit APNs token values, credential verifiers and installation identifiers. Do not export precise geography, notification text or other sensitive data. A successful SELECT is not evidence of delivery eligibility, APNs receipt or recovery. See [observability](../operations/observability.md), [installation contracts](../device-enrollment.md) and [delivery](../architecture/notification-delivery.md).

| File | Purpose and limitations |
| --- | --- |
| [Device.sql](Device.sql) | Aggregate consent/binding/presence indicators; not complete targeting or post-claim checks. |
| [NotificationOutbox.sql](NotificationOutbox.sql) | Recent generalized subject handoff state; not consumer or APNs completion. |
| [NotificationDebug.sql](NotificationDebug.sql) | Bounded composition/ledger correlation, not evidence of receipt. |
| [NotificationProcessing.sql](NotificationProcessing.sql) | Separate ledger, stale-miss and execution counts; no combined conversion rate. |
| [SeriesLocationMatching.sql](SeriesLocationMatching.sql) | Example canonical geography intersection, not lifecycle or recipient eligibility. |
| [RevisionsForSeries.sql](RevisionsForSeries.sql) | Scoped revision lineage and canonical state. |
| [UserActivity.sql](UserActivity.sql) | UTC receipt-day active installation aggregates, not people or location freshness. |
| [IngestionVfxRunbook.sql](IngestionVfxRunbook.sql) | Redirect to the [replay runbook](../replay-ingest-runbook.md). |
| [StaleVerification.sql](StaleVerification.sql) | Historical only; disabled direct mutation bypassed accepted presence and privacy fences. |
| [_scratch.sql](_scratch.sql) | Historical only; disabled broad/sensitive queries and destructive statements. |

The last two historical scripts remain comment-only pointers; original content is available in Git history at the pre-recovery revision. Do not resurrect direct mutation as a supported troubleshooting procedure. Use automated tests with isolated fixtures, authenticated acceptance, and controlled [meso verification](../meso-notification-test-runbook.md). Forge should preserve diagnostic and negative-path verification capability, not these schema-specific queries. These examples were checked against source/model fields, not executed against a database.
