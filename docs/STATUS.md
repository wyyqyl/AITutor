# AI Tutor project status

**Updated** · 2026-12-03

AI Tutor is a self-hosted family learning app. It uses one Flutter client for web, Android and iOS and one FastAPI image for the API and worker. Firebase handles sign-in and PostgreSQL stores family and learning records. Fresh installations start with an empty household library. [Setup](DEPLOYMENT.md)

## Current workflows

| Area | Workflow |
|---|---|
| Family | The first verified parent becomes the administrator. Settings manages child profiles, parent PIN, device pairing, invitations and child-scoped parent access. |
| Library | Parents create and edit practice, timed papers and dictation, then assign saved activities to children with optional due dates. Exercise generation runs in the worker and supports partial drafts, missing-question retry and optional Firebase notifications. [AI question design](AI_Problem_design.md) |
| Today | Children open assigned activities from Tasks and work through due questions in Reviews. Assigned practice opens beneath Today. |
| Dictation | Dictation detects Chinese or English from typed and scanned entries and rejects mixed lists. Both languages support Learn, Practice and Exam with two Azure Speech voices. Chinese lists include character information, stroke order and printable paper in the parent editor. |
| Tutor | Children ask questions and follow-ups in one chat. Photos and PDFs are processed locally so the child can confirm the question. The configured AI provider receives the selected text and returns bounded guidance. [Tutor setup](DEPLOYMENT.md#child-tutor-ai) |
| Progress | Parents can pick a child and view answers, accuracy, review and Tutor time by period. Children can see their own recorded practice. Saved assessments can be corrected by a parent. |

## Tutor and repository cleanup

- Tutor accepts questions and follow-ups with links, email addresses or wording that previously triggered a fixed support response. While a child has an active timed paper, the server blocks Tutor requests for that child and suppresses pending replies. Tutor is available after submission or expiry.
- The old Homework page, standalone Practice tab and retired worksheet screens were removed. Parent Tutor history and the current attachment flow use the active app routes.
- Release 1 starts at Alembic revision `1` with five subjects, an empty question library, and an empty household skill catalogue. Parents can edit AI-suggested skills in the exercise editor, and Accuracy groups independent answers by primary skill. [Deployment](DEPLOYMENT.md#start-with-a-fresh-database)
- `backend/data/exercise_draft_prompt.txt` supplies the instructions for practice sets and timed papers. Exercise draft requests require a subject, grade and at least one question type with a count. The shipped JSON catalogues were removed.
- The local drafting update spells out the JSON field names and types for each format. Automatic repairs receive schema and answer-reveal checks. Validation logs record bounded counts by known field and error type.
- Exercise questions carry an explicit format from authoring through grading. Dictation import rejects invalid typed entries before sending attachments. Photos and files use the same reference endpoint.

## Local verification

- A 20-question Gemini job saved 17 questions in about 75 seconds. Two drawings supplied a string for the rubric and one table supplied blank markers with extra text. The repair response repeated both shape errors. The prompt now includes valid JSON examples and explicit requirements for both formats.
- Queued exercise drafts now allow 90 seconds per text batch, 120 seconds per batch with attachments, and a 10-minute total budget. Completed batches still save as a partial draft when the deadline is reached. Math and Science recommend numerical answers. All question formats remain available under **More types**, and subject changes preserve selected formats.
- Question paper PDFs use aligned question numbers and marks, lettered choices, ruled writing space and real tables. Answer keys contain only question numbers and answers, including accepted variants and individual blank answers. Listening questions use the recording from the saved exercise.
- Seven targeted draft tests passed against a disposable database. Five Flutter checks covered PDF separation, attachment submission and subject selection at phone, tablet and desktop widths. The sample PDFs were rendered and inspected. The local API, worker and web bundle were rebuilt and verified. No live AI requests were needed for these checks.
- The shared AI gateway calls OpenAI Chat Completions through the OpenAI SDK and Gemini GenerateContent through HTTPX. The native Gemini request uses REST field names for system instructions, structured output and inline attachments. Deployments configure these routes with `AI_*` settings. [Provider setup](DEPLOYMENT.md#ai-providers-and-azure-speech)
- Sixty-three targeted backend tests passed with a disposable database and mock providers. Checks covered the two request formats, original image and PDF forwarding, structured replies, message log redaction, dictation scanning, written assessment and Tutor policy. The rebuilt local API and worker loaded the migrated Gemini settings. OpenAPI, the web build, the served bundle and Chrome hot restart passed.
- On December 3, synthetic probes using the standalone script and AI Tutor both received `404 NOT_FOUND` for `gemini-3.8-flash` despite Sub2API listing it. The owner later confirmed that the Sub2API service was working again.
- Exercise drafts support table completion, multi-step answers, selectable text, labeled diagrams, visual choices, drawing, handwriting, plotting, listening, reading aloud and spoken answers. Visuals use bounded diagrams. Listening reuses prepared Azure Speech clips. Speech capture uses on-device recognition. Handwriting recognition produces a provisional transcript and confidence, with the grade left to parent review. Synthetic backend tests exercised generation, playback, grading, review and answer-key isolation for all 11 formats. Flutter tests checked plotting, ink and the speech bridge.
- A disposable PostgreSQL upgrade from revision `3` to `7` kept an existing exam, its question key and the child's saved answer. A separate test database installed the full schema for the targeted tests.
- Progress includes a mistake notebook with previous and next review information. Parents can open a new exercise draft from a mistake, a skill or a supported Tutor history topic. Skill suggestions use fresh independent answers and display an estimate after five graded answers. Targeted tests covered authoring from a skill, rejecting repeat questions, hint progression and assisted-answer recording.
- Multi-blank answers support accepted variants per blank. Parents can opt into equal or weighted partial credit and define criterion marks for written answers. AI rubric feedback remains provisional until parent review. Targeted tests verified fractional scores, mark bounds, rubric feedback, correction history, and exam redaction.
- The exercise editor adds paper and section instructions. Timed papers can be answered one question at a time or as a whole paper. Parents can export separate question and answer PDFs. Targeted Flutter, PDF and PostgreSQL tests checked answer-key separation, shared passages, marks and drafts across views.
- The question player saves edits to the child's exercise and restores them on reopening. Timed papers grade the latest complete saved drafts on submission or expiry. Targeted Flutter and disposable PostgreSQL checks covered restoration, cross-child isolation, expired writes and idempotent scoring.
- Timed papers support explicit submission with an unanswered-question summary, saved review flags, and separate retakes of the same assigned version. Targeted checks covered blocked Tutor requests, sibling access, submission, deadline expiry, retakes and answer-key protection on disposable PostgreSQL.
- Seven targeted Flutter tests and three backend tests covered automatic dictation language, mixed typed and scanned entries, and retrying the same crop. Backend tests used a disposable database and mock gateway. Dart analysis, Ruff, Chrome hot restart and the local web bundle check passed.
- Create exercises remembers form settings on the device. Dictation photo import uses a four-corner crop and sends the selected area to the scan endpoint. Four targeted Flutter tests checked restoration, crop cancellation, removal of pixels outside the selection and the existing dictation import flows. Dart analysis and Chrome hot restart passed, and localhost serves the verified web bundle.
- English dictation photo import asks the configured AI provider to join wrapped lines in passages and return one sentence per entry within the existing length limit. Three targeted validation and import tests passed with synthetic references and a mock gateway.
- Written-answer AI suggestions use the configured provider. The provider-review and child-grant checks and their management commands were removed. AI message logging is an explicit opt-in for the API and worker. [Logging setup](DEPLOYMENT.md#ai-message-logs)
- The offline provider and safety checks run from the synthetic fixtures. All 12 passed after the documentation cleanup, and the remaining local Markdown links and section targets resolved.
- English dictation Learn uses equal-width cards on tablet and desktop and a word list that scales with the window height. The widget checks covered two window heights, drawer toggling and word jumps. Dart analysis and Chrome hot reload passed, and localhost serves the verified web bundle.
- Dictation Learn and Practice now return directly to the mode tabs. Learn supports character selection in the word card and a word list on tablet and desktop. Timed Practice repeats each word and counts down the writing window. The wide workspace navigation drawer can be hidden or shown from the app bar. Ten targeted Flutter widget tests, four backend dictation checks, Dart analysis, Ruff, OpenAPI verification and a Chrome hot reload passed. The disposable PostgreSQL test applied revision `1` and then upgraded to revision `2`.
- VS Code Chrome debug sessions proxy `/api/v1/` to the local backend on port `8781`. Verified API readiness and the expected unauthenticated response from parent sign-in through a fresh Chrome debug server. Firebase authorizes `localhost`.

The owner confirmed provider eligibility and guardian authorization for this local Tutor installation. Development checks use synthetic questions and injected providers. [Provider setup](DEPLOYMENT.md#ai-providers-and-azure-speech)

- A fresh disposable PostgreSQL install at `20261201_38` contained zero skills. Upgrading a separate disposable database from `20261201_37` preserved an existing published exercise without tags.
- Local Compose compared the pre-release schema with release baseline `1`, backed up PostgreSQL and upgraded to revision `2` in place. Verification covered API readiness, existing dictation runs, scoped Learn word jumps, drawer resizing and the 30-second writing-time setting.
- Local Compose at `http://localhost:8781` now serves the checked web bundle and runs database revision `3`. Eight targeted Flutter tests, four synthetic backend checks, Dart analysis, Ruff, OpenAPI verification and Chrome hot reload passed. Checks covered the shared word picker, Practice reveal and hide during a countdown, Exam restart and answer privacy, and assignment completion after a full list.
- A live 20-question draft saved eight questions after the model returned three batches that failed schema validation and two questions that revealed their answers. Nine targeted checks with mock providers passed for the prompt and repair update. The local API and worker were updated, and the saved draft remains retryable. A live retry is pending.
- The Skills work passed 30 targeted backend checks with mock providers and four Flutter widget tests. Checks covered the shortlist limit, household and subject isolation, saved label reuse, editing and answer drill-down.
- Nine targeted draft checks passed using test doubles and a disposable database, including missing and empty counts, attachment forwarding, partial draft retry and a 50-question paper. Other targeted backend checks covered assigned exercises, review scheduling, parent scope and Tutor follow-ups.
- The fallback cleanup passed 40 targeted backend checks and 10 Flutter tests. The local database had a format on every saved question in the Library, assignments and published sets.
- All 40 targeted Flutter tests passed across the gallery, task filters and Progress. Dart analysis, Ruff, the OpenAPI comparison, the Flutter web build and the backend image build passed.

## Release checks still open

- Verify a signed-in Tutor reply through the configured gateway.
- Validate native iOS and Android behavior on physical devices, including camera, speech, push and permissions.
- Set the production backup destination and perform a restore drill before broader family rollout. [Deployment guide](DEPLOYMENT.md)

The AI question design still tracks deferred work. Parent-authored drafting, timed papers, grading, revision, multimedia formats and PDF export are implemented. Child-initiated generation, bilingual papers, exact difficulty counts, curriculum mapping, reusable worksheet references and shared non-text stimuli remain open. Agent-led planning and assignment are future proposals. [AI question design](AI_Problem_design.md#17-implementation-status)

## Release 1 deployment

- AI Tutor serves commit `6d36c71` at `https://tutor.stephen.bid` from `/home/ubuntu/docker/aitutor/backend`. The PostgreSQL upgrade from revision `3` to `7` passed on an isolated copy before deployment. Existing family and activity counts matched after the upgrade. The pre-deployment database dump, web bundle and rollback image are retained on the VPS. Public API readiness and the web bundle checksum passed. Existing OpenAI and Firebase settings were preserved.
- The PowerShell deployment script passed a build-only run on the live VPS. An isolated deployment with synthetic configuration passed a database upgrade, backup and web checksum check, and restored the previous release after an injected cutover failure. [Deployment command](DEPLOYMENT.md#deploy-to-the-existing-vps-from-windows)
- Fourteen targeted backend tests passed against the release baseline. The ARM64 API and worker started successfully. Verified public HTTPS, API readiness, the deployed Flutter bundle, and registration routing through Cloudflare from two networks. First administrator sign-in and live provider checks are still pending.
