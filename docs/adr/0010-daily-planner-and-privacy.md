# ADR 0010 · Plan publication and child data lifecycle

**Status** · Implemented for local synthetic verification | **Date** · 2026-11-26

## Daily plans

The Daily Plan was retired on 2026-11-30 when assignments moved to the household Library. The following records the original design. [Current household workflow](0013-household-tasks-and-dictation.md)

Use the Hong Kong calendar day and one plan per child per day. The practice budget defaults to 20 minutes. Homework estimates are counted separately. Consider parent homework due dates, assessment scope, due recall, evidence of weak skills and the parent’s focus subject in deterministic order. Surface tasks that exceed the selected budget. The assessment entry holds the parent’s scope and date, and the plan preview lists the scope and estimates.

The existing worker looks for missing days in bounded batches. A child row lock and a unique day key make retry and catch-up safe. Parent rebuilds, edits and approvals append immutable snapshots. The approval pointer is the child’s view. Assigned homework carries forward until checked off or archived. Deferrals follow the next applicable plan. Completion of practice requires a matching independent attempt after publication. Homework check-offs are child-reported activity. Assessment and FSRS use their original evidence rules.

## Privacy and restoration

Require recent parent sign-in for child export, retention changes and deletion. Deliver a scoped JSON export and separately authenticated original files. Use the configured expiry limits for temporary captures and tutor transcripts when cleanup is enabled. Keep live cleanup disabled until the owner reviews retention. Preserve approved school materials and learning evidence according to the child’s deletion lifecycle.

Delete the child and dependent data in one scoped database transaction. The same transaction records a minimal deletion receipt. The worker writes a separate journal and removes the child’s file directory, then marks completion. Restore into an isolated stack and replay the latest journal before startup. Protect the off-host copy of the journal for the lifetime of the database backups. [Backup and restore runbook](../DEPLOYMENT.md#backup-restore-and-monitoring)

Production eligibility requires owner approval of actual retention and consent, device qualification and an encrypted off-host destination. Any live provider route also requires separate provider eligibility. [Provider eligibility](0002-provider-eligibility.md)
