# AI Tutor project status

**Updated** · 2026-12-01

AI Tutor is a self-hosted family learning app. It uses one Flutter client for web, Android and iOS and one FastAPI image for the API and worker. Firebase handles sign-in and PostgreSQL stores family and learning records. Fresh installations start with an empty household library. [Setup](DEPLOYMENT.md)

## Current workflows

| Area | Workflow |
|---|---|
| Family | The first verified parent becomes the administrator. Settings manages child profiles, parent PIN, device pairing, invitations and child-scoped parent access. [Walkthrough](IDENTITY_DEMO.md#parent-enrollment-and-devices) |
| Library | Parents create and edit practice, timed papers and dictation, then assign saved activities to children with optional due dates. Exercise generation runs in the worker and supports partial drafts, missing-question retry and optional Firebase notifications. [Walkthrough](IDENTITY_DEMO.md#try-parent-authored-practice-sets) |
| Today | Children open assigned activities from Tasks and work through due questions in Reviews. Assigned practice opens beneath Today. |
| Dictation | English and Chinese lists support Learn, Practice and Exam. Azure Speech supplies two voices per language. Chinese lists include character information, stroke order and printable paper in the parent editor. [Decision](adr/0013-household-tasks-and-dictation.md) |
| Tutor | Children ask questions and follow-ups in one chat. Photos and PDFs are processed locally so the child can confirm the question. LiteLLM receives the selected text and returns bounded guidance. [Decision](adr/0009-guided-tutor.md#child-tutor-ai) |
| Progress | Parents can pick a child and view answers, accuracy, review and Tutor time by period. Children can see their own recorded practice. Saved assessments can be corrected by a parent. [Evidence decision](adr/0006-learning-evidence.md) |

## Tutor and repository cleanup

- Tutor accepts questions and follow-ups with links, email addresses or wording that previously triggered a fixed support response. The backend still validates model replies and the Tutor session. Timed papers can run alongside Tutor, with their deadlines and private answer keys enforced by the exam endpoints.
- The old Homework page, standalone Practice tab and retired worksheet screens were removed. Parent Tutor history and the current attachment flow use the active app routes.
- Release 1 starts at Alembic revision `1` with five subjects, an empty question library, and an empty household skill catalogue. Parents can edit AI-suggested skills in the exercise editor, and Accuracy groups independent answers by primary skill. [Deployment](DEPLOYMENT.md#start-with-a-fresh-database) · [Evidence decision](adr/0006-learning-evidence.md#exercise-skills)
- `backend/data/exercise_draft_prompt.txt` supplies the instructions for practice sets and timed papers. Exercise draft requests require a subject, grade and at least one question type with a count. The shipped JSON catalogues were removed.
- The local drafting update spells out the JSON field names and types for each format. Automatic repairs receive schema and answer-reveal checks. Validation logs record bounded counts by known field and error type.
- Exercise questions carry an explicit format from authoring through grading. Dictation import rejects invalid typed entries before sending attachments. Photos and files use the same reference endpoint.
- The signed-in walkthrough replaces the outdated redesign proposal. Requirements, system design, the milestone plan and ADRs remain in the repository.

## Local verification

- English dictation Learn uses equal-width cards on tablet and desktop and a word list that scales with the window height. The widget checks covered two window heights, drawer toggling and word jumps. Dart analysis and Chrome hot reload passed, and localhost serves the verified web bundle. [Dictation decision](adr/0013-household-tasks-and-dictation.md)
- Dictation Learn and Practice now return directly to the mode tabs. Learn supports character selection in the word card and a word list on tablet and desktop. Timed Practice repeats each word and counts down the writing window. The wide workspace navigation drawer can be hidden or shown from the app bar. Ten targeted Flutter widget tests, four backend dictation checks, Dart analysis, Ruff, OpenAPI verification and a Chrome hot reload passed. The disposable PostgreSQL test applied revision `1` and then upgraded to revision `2`. [Dictation decision](adr/0013-household-tasks-and-dictation.md)
- VS Code Chrome debug sessions proxy `/api/v1/` to the local backend on port `8781`. Verified API readiness and the expected unauthenticated response from parent sign-in through a fresh Chrome debug server. Firebase authorizes `localhost`.

The owner confirmed provider eligibility and guardian authorization for this local Tutor installation. Development checks use synthetic questions and injected providers. [Provider decision](adr/0002-provider-eligibility.md)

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

## Release 1 deployment

- AI Tutor is running at `https://tutor.stephen.bid` on the VPS from `/home/ubuntu/docker/aitutor/backend`. PostgreSQL is at revision `1`. Firebase authorizes the production hostname. The existing Compose projects on the VPS stayed up.
- Fourteen targeted backend tests passed against the release baseline. The ARM64 API and worker started successfully. Verified public HTTPS, API readiness, the deployed Flutter bundle, and registration routing through Cloudflare from two networks. First administrator sign-in and live provider checks are still pending.
