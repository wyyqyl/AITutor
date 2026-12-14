# AI Tutor project status

**Updated** · 2026-12-14

AI Tutor is a self-hosted family learning app for Android, iOS and web. Flutter serves the client, Firebase handles sign-in, and a shared FastAPI image runs the API and worker with PostgreSQL. Fresh households start with an empty library. [Setup](DEPLOYMENT.md)

## Current workflows

| Area | Workflow |
| --- | --- |
| Family | The first verified parent becomes administrator. Family owners can add the first child directly from Progress. Settings manages child profiles, parent PIN, pairing, invitations and child-scoped access. |
| Library | Parents create, review and assign practice, timed papers and dictation. Background drafting supports partial results and retries. Parents can export separate question and answer PDFs. |
| Today | Today highlights the next unfinished assignment. When none are due today and other work remains, it opens Pending. A child’s manual filter choice survives switching to Reviews and back. The player saves drafts, and timed papers support review flags, an unanswered-question summary and separate retakes. |
| Dictation | Chinese and English lists support Learn, Practice and Exam with large, labeled controls. Children can pick individual words from the list header or the current sentence in Learn and revealed Practice. Picks reopen for editing on the same device. Previous and Next move between cards without marking them. They can join adjacent Chinese characters, reveal a hint, check their answer and repeat only the words marked Try later. Android, iOS and web use cached or on-demand Azure Speech for word review. Unavailable audio controls stay hidden. Setup shows word selection first, then shared Voice and playback speed, then one panel for the mode choices, mode settings and Start button. A checkmark highlights the chosen mode and the Start button names it. The speed slider uses the labels Slow, Normal and Fast. Children can change voice and round options during Learn and Practice and adjust speed in any mode. Azure Speech audio speaks punctuation names. Saved lists support row and multiline editing. Photo imports use a confirmed crop and detect the list language. |
| Tutor | Children ask questions and follow-ups. The server processes attachments locally, and the AI provider receives the confirmed question text. Tutor pauses access during timed papers. |
| Progress | Families track answers, accuracy, review and Tutor time. Parents can open all assignments or switch to a child from this screen. Parents can correct assessments and start practice from mistakes or skills. |

Tutor, exercise and dictation uploads support photo library selection on Android and iOS. The app compresses photos before applying the upload budget. [Attachments](DEPLOYMENT.md#parent-reference-attachments)

## Local verification

- The VPS client now runs in Python on Windows and macOS. PowerShell forwards to it. The original remote Bash procedure is unchanged. Three offline deployment tests passed on macOS. Both CLI modes also passed with real Git archives, Windows line endings, paths containing spaces and simulated build and network commands. Native Windows and a live deployment remain unverified.

- Word review saves sentence and word offsets plus the Chinese grouping switch per child, assignment and version on the device. Single-sentence edits retain picks from other sentences. Review stays separate from grades and assignment completion. The review audio API accepts only locations in the assigned list, validates access again after synthesis and limits new clips per task version and voice. Revision 9 isolates this cache from full-list audio and exam timing.
- All 11 targeted dictation and contract checks passed on fresh disposable PostgreSQL. The revision 8 to 9 upgrade passed, along with Ruff and the OpenAPI check. In the full backend suite 102 of 107 passed. The same five PDF and material processing tests failed on the unchanged commit fabb183 on this Mac. The offline parser fails when setting its address-space limit. Live Azure calls and physical-device playback remain unverified.
- All 112 Flutter tests, Dart analysis, the release web build, the Android debug build and the iOS simulator build passed. Chromium verified the request for a selected word and replay against a synthetic audio service, with no device speech. Word review tests covered Android and iOS playback, saved selection isolation, tricky-word retries, exam lockout, returning to Practice and enlarged text at 320 pixels. Chromium checks with synthetic gallery sessions covered reopening saved picks, navigating in both directions and hiding audio when a clip is unavailable. Checks covered 390, 768 and 1440 pixels in English and zh-HK with external requests blocked.

- The family interface now uses an illustrated sign-in screen, separate registration and pairing forms, labeled assignment actions and updated light and dark themes. Switching roles clears the sign-in fields. Profile creation still requires the family owner and switching back to a parent uses the existing access checks. The app bundles Nunito and its SIL Open Font License alongside the existing Chinese fonts.
- All 105 Flutter tests, Dart analysis and the release web build passed. The gallery covered task filtering, review navigation, registration, owner and invited-parent access, assignment editing and timed-paper confirmation. Thirteen Chromium checks used synthetic sessions at 320, 390, 768 and 1440 pixels in English and zh-HK, with external requests blocked. Physical devices and live sign-in remain unverified for this redesign.

- Regenerated the OpenAPI snapshot for the dictation options endpoint after reproducing the CI contract test failure. All 107 tests from the backend workflow passed on a fresh disposable PostgreSQL database, along with Ruff and the snapshot check.
- The round header places Settings immediately before word progress in Learn, Practice and Exam. Dart analysis and all nine task workflow tests passed, including alignment at phone, tablet and desktop widths.
- The simplified dictation speed labels passed Dart analysis and all nine task workflow tests.
- Dictation setup ordering and mode settings passed Dart analysis, nine task workflow tests and 42 gallery tests. The layout checks covered 320, 390, 768 and 1440 pixels.
- The dictation mode selector and mode-specific Start labels passed the Flutter suite and Dart analysis. Tests covered phone, tablet and desktop widths, large text, and the locked mode selector for an unfinished exam.
- The shared Playback speed row passed layout checks at 320, 390, 768 and 1440 pixels. All 51 workflow and gallery tests and Dart analysis passed.
- Dictation passed 101 Flutter tests, Dart analysis and 28 family-task tests on disposable PostgreSQL. Synthetic fixtures covered phone, tablet and desktop layouts, saved voice migration, the shared speed slider before the first word and during rounds, and changes to an active Learn or Practice round. The options route preserves the current word and is restricted to the assigned child’s Learn and Practice rounds. Exam stays forward-only with server-controlled timing and private answers. The Chrome gallery runner stalled during initialization, and the reload recompiled with no browser client attached. Physical-device audio and live Azure playback remain unverified.
- Native Google and paired child sessions restore on reopening while valid. Fresh parent authentication blocks only the protected action and relocks temporary parent workspaces when required. All 100 Flutter tests and Dart analysis passed, including mocked child restoration and the dictation editor at phone, tablet and desktop widths. Edge hot reload passed for the editor changes.
- Spoken punctuation passed 24 family-task tests with mocked Azure requests. Six targeted checks passed after adding parentheses for all four voices. Fresh migration and a revision 7 upgrade passed on disposable PostgreSQL. Saving a list with older punctuation clips prepares a new audio version and preserves prior assignments. Live Azure playback still needs verification.
- All app builds accept a configured private IPv4 HTTP origin. Eleven Flutter configuration and transport tests, Dart analysis, Firebase exporter checks and Android hot reload passed. The local Compose override publishes `192.168.33.176:8781` alongside loopback. The installed Android debug build previously received HTTP 200 through its own API client over Wi-Fi. [Native setup](DEPLOYMENT.md#build-android-and-ios)
- Earlier regression checks covered attachment routing and compression, cross-child isolation, answer-key protection, grading, draft retries and dictation cropping. The test runs used synthetic fixtures, mock providers and disposable PostgreSQL databases.
- OpenAI Chat Completions and native Gemini GenerateContent use the shared AI gateway. The owner confirmed provider eligibility and guardian authorization for the local Tutor installation. AI message logging requires explicit opt-in. [Provider setup](DEPLOYMENT.md#ai-providers-and-azure-speech)

## Release 1 deployment

Release 1 deployed commit `6d36c71` to `https://tutor.stephen.bid`. The PostgreSQL upgrade from revision `3` to `7` preserved existing family and activity counts. Public readiness and web bundle checks passed. The VPS retained the database backup, web bundle and rollback image. The deployment script also passed an isolated upgrade and recovery test. [Deployment command](DEPLOYMENT.md#deploy-to-the-existing-vps-from-windows-or-macos)

## Release checks still open

- Register the installed Android debug APK’s SHA-1 in the shared Firebase project once authorized. The bundled web OAuth client matches Firebase.
- Verify first administrator sign-in on the public deployment and a signed-in Tutor reply through the configured gateway. A live retry of a partial exercise draft is pending.
- Verify native photo pickers, camera, speech, push and permissions on physical devices. Verify LAN access on an iPhone.
- Set the production backup destination and perform a restore drill before broader rollout. [Backup and restore](DEPLOYMENT.md#backup-restore-and-monitoring)

The design document tracks deferred generation, curriculum mapping and reusable references. [AI question design](AI_Problem_design.md#17-implementation-status)
