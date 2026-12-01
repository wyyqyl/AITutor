# ADR 0003 · Parent identity and child device pairing

**Status** · Accepted for local verification with Firebase | **Updated** · 2026-12-01

## Decision

Use Firebase Auth as the parent identity adapter and PostgreSQL for approved membership, roles and scope. An administrator verifies a registered Firebase account and approves its UID in PostgreSQL. Pair each child device using a five-minute server code minted under recent parent authentication. Child profiles use an alias and grade, and each paired device has its own principal. Store the code digest and create the device principal in the redemption transaction. Exchange the Firebase custom token for an ID token using the client SDK. Recover an interrupted mint or exchange with the original redemption key before the code expires. Validate the resulting ID token in the API and derive household, role, child and device from DB state. [System design §3](../SYSTEM_DESIGN.md#3-identity-and-boundaries-auth-0103-sec-02) · [Firebase custom tokens](https://firebase.google.com/docs/auth/admin/create-custom-tokens) · [Firebase ID tokens](https://firebase.google.com/docs/auth/admin/verify-id-tokens)

Check verified authentication within five minutes for fresh parent actions. Use Firebase's `auth_time` for Google and password sign-ins and the server's grant issuance time for PIN unlocks. Apply revocation-sensitive verification where indicated. Invalidate a paired principal in the DB immediately and recheck active streams and queued effects. Firebase's `revoke_refresh_tokens(uid)` revokes at UID scope. Use distinct child device UIDs and keep DB revocation authoritative while completing provider-side cleanup. [Firebase Admin Python auth API](https://firebase.google.com/docs/reference/admin/python/firebase_admin.auth) · [Revocation](https://firebase.google.com/docs/auth/admin/manage-sessions)

## Administrator and shared devices

On an empty database, the first verified adult with recent Firebase sign-in becomes administrator. Serialize the first claim and later approvals in PostgreSQL. New verified adults request approval. The administrator manages the queue and approval requires recent authentication. Each approval creates a separate household.

An authenticated parent can switch directly to an enabled child. Persist an installation key per child and reuse the same shared child principal on the server. Store the optional six-digit PIN as a salted and peppered PBKDF2 hash and enforce the attempt window in PostgreSQL. Keep the 30-minute unlock grant in app memory. Validate the grant and child credential together for each protected API call and load the linked parent's current household and administrator status. A fresh PIN unlock permits the same sensitive actions as a fresh Firebase sign-in. A PIN change invalidates existing grants. [Household tasks and access](0013-household-tasks-and-dictation.md)

## Consequences

- Local verification uses the dedicated Firebase project with real adult authentication and synthetic children. Export the public SDK settings through Firebase CLI to `app/assets/firebase.json`. The server derives its project ID from the read-only Admin mount at `backend/secrets/firebase-admin.json`. Check token revocation and reject the emulator environment guard at startup. Identity defaults to disabled when unconfigured. Automated tests inject identity and time through the application factory. [Local setup](../IDENTITY_DEMO.md)
- The web app restores the current tab's Firebase session. Refresh after a PIN unlock clears the in-memory grant and restores the underlying child session. A direct Google or password sign-in restores the parent's Firebase session on refresh. Sign-out clears the active role. The next request checks for a revoked device or disabled profile. Local access changes are versioned and audited. External child data uses provider-specific authorization. [Provider eligibility](0002-provider-eligibility.md)
- Confirm Firebase privacy and deletion terms and the production enrollment process before onboarding real families. [Provider eligibility](0002-provider-eligibility.md)
