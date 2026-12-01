# ADR 0012 · Speech and timed papers

**Status** · Accepted for local synthetic review | **Date** · 2026-11-27

Azure Speech generates dictation audio from parent-reviewed vocabulary. [Household tasks and dictation](0013-household-tasks-and-dictation.md)

## Speech

Use short on-device recognition turns in the tutor. Web requires installed local language packs and an explicit local recognition setting. Android uses the on-device recognizer on API 31 and later. iOS checks on-device support before starting a recognition request that requires it. The child edits the transcript before submitting it through the regular tutor route. Recording ends on cancel, backgrounding or the cutoff. Keep raw audio in device memory for that turn.

The server reserves at most ten seconds against the active Tutor lease and enforces daily voice minutes and a ten-minute session ceiling. A retry uses the same reservation. The reservation and the typed turn check current child scope and policy. [Provider eligibility](0002-provider-eligibility.md)

## Timed papers

The assignment freezes the paper duration and question version. The server starts one deadline on first open and records each answer once. Results, hints and solutions are private while the paper runs. Tutor chat is available during a paper. Completion and timeout release the marks under the current grading policy. Timed attempts appear in evidence separately from independent practice. [Tutor decision](0009-guided-tutor.md#child-tutor-ai)
