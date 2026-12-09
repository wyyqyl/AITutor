# AI Tutor project status

**Updated** · 2026-12-09

AI Tutor is a self-hosted family learning app for Android, iOS and web. Flutter serves the client, Firebase handles sign-in, and a shared FastAPI image runs the API and worker with PostgreSQL. Fresh households start with an empty library. [Setup](DEPLOYMENT.md)

## Current workflows

| Area | Workflow |
| --- | --- |
| Family | The first verified parent becomes administrator. Settings manages child profiles, parent PIN, pairing, invitations and child-scoped access. |
| Library | Parents create, review and assign practice, timed papers and dictation. Background drafting supports partial results and retries. Parents can export separate question and answer PDFs. |
| Today | Children open assignments and due reviews. The player saves drafts, and timed papers support review flags, an unanswered-question summary and separate retakes. |
| Dictation | Chinese and English lists support Learn, Practice and Exam with Azure Speech. New audio speaks punctuation names. Saved lists support row and multiline editing. Photo imports use a confirmed crop and detect the list language. |
| Tutor | Children ask questions and follow-ups. The server processes attachments locally, and the AI provider receives the confirmed question text. Tutor pauses access during timed papers. |
| Progress | Families track answers, accuracy, review and Tutor time. Parents can correct assessments and start practice from mistakes or skills. |

Tutor, exercise and dictation uploads support photo library selection on Android and iOS. The app compresses photos before applying the upload budget. [Attachments](DEPLOYMENT.md#parent-reference-attachments)

## Local verification

- Native Google and paired child sessions restore on reopening while valid. Fresh parent authentication blocks only the protected action and relocks temporary parent workspaces when required. All 100 Flutter tests and Dart analysis passed, including mocked child restoration and the dictation editor at phone, tablet and desktop widths. Edge hot reload passed for the editor changes.
- Spoken punctuation passed 24 family-task tests with mocked Azure requests. Six targeted checks passed after adding parentheses for all four voices. Fresh migration and a revision 7 upgrade passed on disposable PostgreSQL. Saving a list with older punctuation clips prepares a new audio version and preserves prior assignments. Live Azure playback still needs verification.
- All app builds accept a configured private IPv4 HTTP origin. Eleven Flutter configuration and transport tests, Dart analysis, Firebase exporter checks and Android hot reload passed. The local Compose override publishes `192.168.33.176:8781` alongside loopback. The installed Android debug build previously received HTTP 200 through its own API client over Wi-Fi. [Native setup](DEPLOYMENT.md#build-android-and-ios)
- Earlier regression checks covered attachment routing and compression, cross-child isolation, answer-key protection, grading, draft retries and dictation cropping. The test runs used synthetic fixtures, mock providers and disposable PostgreSQL databases.
- OpenAI Chat Completions and native Gemini GenerateContent use the shared AI gateway. The owner confirmed provider eligibility and guardian authorization for the local Tutor installation. AI message logging requires explicit opt-in. [Provider setup](DEPLOYMENT.md#ai-providers-and-azure-speech)

## Release 1 deployment

Release 1 deployed commit `6d36c71` to `https://tutor.stephen.bid`. The PostgreSQL upgrade from revision `3` to `7` preserved existing family and activity counts. Public readiness and web bundle checks passed. The VPS retained the database backup, web bundle and rollback image. The deployment script also passed an isolated upgrade and recovery test. [Deployment command](DEPLOYMENT.md#deploy-to-the-existing-vps-from-windows)

## Release checks still open

- Register the installed Android debug APK’s SHA-1 in the shared Firebase project once authorized. The bundled web OAuth client matches Firebase.
- Verify first administrator sign-in on the public deployment and a signed-in Tutor reply through the configured gateway. A live retry of a partial exercise draft is pending.
- Verify native photo pickers, camera, speech, push and permissions on physical devices. Verify LAN access on an iPhone.
- Set the production backup destination and perform a restore drill before broader rollout. [Backup and restore](DEPLOYMENT.md#backup-restore-and-monitoring)

The design document tracks deferred generation, curriculum mapping and reusable references. [AI question design](AI_Problem_design.md#17-implementation-status)
