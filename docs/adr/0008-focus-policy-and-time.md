# 0008 · Focus limits and server time

**Status** · Accepted for local synthetic development, 2026-11-25. The owner confirmed the time, turn and redirect defaults.

## Decision

Each child has 30 minutes of admitted AI activity per Hong Kong calendar day. Each tutor session has 20 admitted free-input turns and closes free input after three consecutive confirmed off-topic turns. The daily turn total is a reporting metric. A parent can edit these limits per child. Independent practice, fixed help and pauses use no AI time.

PostgreSQL serializes changes on the child row. One reservation across devices and modes covers at most 30 seconds. The server measures elapsed time, releases the unused portion on pause, and bounds each reservation by the current budget, session deadline and family midnight. A disconnected device can leave at most its last reserved segment to settle. The synthetic implementation applies the proposed eight-minute block to Grades 1–2 and twelve minutes to Grades 3–6. Skill-linked games have a separate daily time allowance. Explore requires a parent-approved subject and permits one bounded session per family day.

The session objective references an existing scoped exercise and its versioned skill. A policy change ends the current reservation. Resume rechecks the current settings, consent and device. A fresh parent can grant an audited reopening for a specific session for 1–15 minutes or approve one specific next exercise after a focus closure. Daily time, session turn limits and provider restrictions still apply. Submitting a practice answer, switching devices or retrying a turn cannot reset the closure.

The synthetic intent stub returns fixed actions and bilingual feedback. Explicit help and safety use local reviewed templates. No external modality is enabled. The usage report exposes totals and decision reasons and omits help and safety events. The upcoming tutor milestone must additionally check eligibility, consent and policy at output release and cancel stale work before any real provider is considered.

## Evidence

The [focus tests](../../backend/tests/test_focus.py) exercise simultaneous devices, fraction-of-a-second accounting, midnight, idle expiry, stale retries, parent reauthentication, approvals, fixed help and independent practice. The [local demo](../IDENTITY_DEMO.md#verify-access-boundaries) creates a synthetic example that can be inspected in the parent workspace.
