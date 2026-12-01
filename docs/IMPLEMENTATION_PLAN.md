# Personal Learning Companion — Implementation Plan

**Version:** 1.0 | **Date:** 2026-11-24 | **Status:** Ready for Phase 0 review

Read [requirements](REQUIREMENTS.md), [system design](SYSTEM_DESIGN.md) and [AGENTS.md](../AGENTS.md) first. Use [CODEX_PROMPTS.md](CODEX_PROMPTS.md) to run one milestone at a time. Do not implement this entire roadmap in a single agent session. Prioritize validated learning behavior, safety and UI consistency over feature count.

## 1. Delivery strategy

Vertical slices, not weeks of framework scaffolding. The first usable release covers **Chinese, English, mathematics and other school subjects** with text tutoring, interactive practice, learning memory, basic dictation, plans, materials, parent control and enforced focus policy. Advanced voice, handwriting, full mock exams, games and pet are subsequent increments. The target devices are Android phones/tablets, iPhones/iPads and web. No deadline assumed; completion is based on gates. Release real child-facing cloud functionality only after the provider/safety gate passes. Until then use synthetic fixtures and approved deterministic practice. Do not move a blocked capability into production behind an unenforced warning.

| Phase | Outcome | Dependencies | Release |
|---|---|---|---|
| 0 — Foundation and design | Working skeleton, UI gallery, dependency and provider decisions | None | Developer preview only |
| 1 — Evidence and practice | All four subject categories, family auth, focus, saved practice and memory | 0 | Synthetic practice alpha |
| 2 — Materials and tutor | Photo/PDF -> reviewed question -> bounded adaptive tutor -> independent check | 1 | Synthetic tutor alpha; real AI gated |
| 3 — Personal planner and pilot | Parent approval, due review, progress, correction, deployment, safety and restore. Prioritize AI practice authoring and text homework help before Phase 4. | 2 | **P0 first usable family release** |
| 4 — Voice, deeper activities and exam support | Teacher-like voice, interactive diagrams, speech assessment, weekly reports, mock papers | 3 | P1 subject to gates |
| 5 — Engagement and advanced knowledge | Bounded games, XP/streaks/pet, deeper retrieval and durable jobs if justified | 4 (independent features may branch after 3) | P1/P2 |

### Working method

Every milestone is a small PR-sized unit with requirements IDs, test cases and a demo. Update `docs/STATUS.md` with phase, milestone, completed work, exact tests/results, open decisions and next task. Add ADRs for material decisions, not a new spec for every function. Never mark complete when a test is skipped; distinguish code complete, verified, blocked and approved. Continue through owner-authorized milestones until a decision or approval gate. A phase gate may require parent approval or real device test; report actual evidence and stop. If initial repo is empty, create the foundation only after inspecting docs and recording decisions. Use Git diffs and keep unrelated changes. For greenfield development, start with contract and vertical slices; do not build speculative abstractions.

## 2. Phase 0 — architecture, provider gate and design foundation

**Goal:** Prove feasibility on actual infrastructure and agree on the visual language before adding feature screens. Requirements: SEC-01–04, UI-01–03, QA-01, PERF-02, REL-02.

| Milestone | Deliverables | Acceptance evidence |
|---|---|---|
| 0.1 Repository and decisions | Read five docs; create STATUS, ADRs for framework versions, auth/enrollment, learning engine, provider eligibility, hosting and UI. Inspect installed Flutter/Dart/Python/Docker. Pin compatible dependencies with uv/Flutter lock files. | Reproducible toolchain/version list, no conflicting previous Pi Durable code, no real data; mark unknowns explicitly. |
| 0.2 Provider and local runtime spike | Review current official child-facing API terms/region, endpoint retention, consent and account eligibility for LLM, vision, speech, Firebase, FCM. Record allowlist schema and default deny. Check local Docker CPU/RAM/disk and disposable PostgreSQL startup. Check candidate OCR wheels/licensing with synthetic input. | Provider matrix approved or blocked, test mode denies all real external AI; local PostgreSQL and OCR smoke or documented blockers; local resource report. Do not use real children's data. |
| 0.3 Backend and contracts | Compose PostgreSQL/API/worker scaffold, health endpoints, settings, migrations, test DB, auth interfaces and fake clock/model; `/api/v1` OpenAPI snapshot. CI format/lint/unit/contract checks. | `docker compose up` dev, readiness, initial migration and rollback/rebuild on disposable DB, fake-model smoke; logs no sensitive data. |
| 0.4 Design system gallery | Flutter project, role shells/navigation, Material 3 light/dark semantic tokens, localization, adaptive layout, reusable components and fixture screens (parent overview, Today, question player, tutor, material review). | Screenshots at 390, 768, 1440 in both themes; 320 and 200% scale tests, zh-HK/en; loading/error/empty/blocked states. Product owner approves style before full screens. |
| 0.5 Safety/evaluation baseline | Synthetic question bank and adversarial fixtures; evaluation rubric for teaching, correctness, focus, safety, language and uncertainty. Plan for reporting/escalation, data export/delete and retention. | Baseline corpus checked by developer/parent; fixed help route mock tested; no live providers without explicit enablement. |

**Gate:** Phase 0 complete only with buildable backend/app shell, approved UI gallery, verified dependencies or documented blockers, no secrets, provider matrix and default-deny path, a reproducible setup. Real device/account access may be unavailable; record blocked evidence and request specific parent action, do not fake approval. Do not implement tutor agent or full screens in Phase 0. Provider gate may remain blocked without blocking synthetic development; cannot launch live AI while blocked.

## 3. Phase 1 — family identity, evidence, subject practice

**Goal:** Build a deterministic end-to-end learning loop before LLM integration. Requirements AUTH-01–03, CHI-01/02, ENG-01, MATH-01/02, GEN-01, LRN-01–04, FOC-01–07, TUT-05/07/10, PAR-02/03, GAME-01, SEC-02/03.

| Milestone | Work | Demo and acceptance |
|---|---|---|
| 1.1 Identity | Parent Firebase adapter + emulator/fake in tests, membership, child principal pairing, consent, device revoke, role switch. DB-scope repositories and route checks. | Parent creates two synthetic profiles, each paired on separate devices; child cannot see sibling/parent data by ID substitution or deep link; reauth and revoke tested. |
| 1.2 Learning domain | Subjects/skills/DAG, immutable item versions, answer key separation, attempt idempotency, independent vs assisted flags, assessment revisions, source provenance. | Save three item kinds and query progress; retry same submission once; cannot leak private key before answer; no mastery for assisted. |
| 1.3 Math and common player | Numeric/fraction/choice/input renderers; reproducible generators for grade-level arithmetic/word problems, exact check and explanation steps. | Seeded randomized tests cover arithmetic, fractions, units; no unsafe parse/eval; one-question player pause/resume. |
| 1.4 Chinese slice | Synthetic reviewed character/word lists with recognition, components, context and basic dictation; Cantonese/Mandarin audio selection, approved TTS or manual/device fallback. | Distinguish 晴/睛, record recognition separate from writing; hide dictation answer; variants policy and uncertainty; no fake handwriting grade. |
| 1.5 English and general slice | Reviewed vocabulary, spelling, phonics/listening, comprehension, grammar, writing/speaking prompts; general studies fact/short answer; mark subjective provisional. | All four subject categories share player; English default instruction, optional Chinese scaffold; source and skill saved; voice unavailable state works. |
| 1.6 Evidence/FSRS | Implement rule version, prerequisite remediation, mistake clustering, `fsrs` adapter, review logs, correction replay, progress summary and goal/badge events. | Separate days and independent transfer update mastery; uncertain/assisted never positive mastery; fake-clock due review; replay corrections and dedupe reward. |
| 1.7 Policy and time | Versioned study limits, central authz/consent, intent stub/fixed help, active lease accounting, server quota and game hooks, audit + parent reauth. | Parallel tabs/devices share budget; stale/expired lease, midnight, pause/resume, revoked policy, direct API attempt blocked; unrelated redirect and safety route tested. |
| 1.8 Parent progress UI | Dashboard, evidence drilldown, corrections, policy configuration, child progress map and accessible layouts. | Parent corrects an item, derived evidence refreshes; visual review across target widths and themes. |

**Gate:** two synthetic children complete practice in all subjects; saved attempts survive server restart; correct independent/assisted counts; due queue and correction replay validated. Policy must exist before real AI, not after. Run affected backend integration suite, Flutter widget/contract tests, targeted device/web smoke. Use no paid models by default. Basic handwritten/voice input may be saved as unassessed with clear fallback; never promise automatic recognition.

## 4. Phase 2 — material library and adaptive AI tutor

**Goal:** A reviewed material-grounded homework workflow with a safe, bounded tutor. Requirements MAT-01–04, TUT-01–07/10, FOC-01–07, SEC-01/04, COST-01, REL-01.

| Milestone | Work | Demo and acceptance |
|---|---|---|
| 2.1 Jobs and files | Private file store, upload limits/quarantine, job lease/retry/reclaim, state transitions, deduplication, outbox scaffold. | Upload synthetic PDF/photo; stop worker during extraction then restart; no duplicate revision; invalid file refused; inaccessible sibling file. |
| 2.2 Extraction/review | Text PDF and printed OCR, page regions, extraction flags, editable vocab/questions/scope dates; parent approval/version. Child homework capture/crop/confirm, simple ink capture, parent review. | Correct “16” vs “18” before tutor; keep source/version; no extraction confidence claims without signal; OCR failure fallback manual entry. |
| 2.3 Scoped retrieval | Approved material/tag/page/keyword search, source provenance, context assembly, curated educational links/excerpts; injection defense. | Retrieve correct school source across two households; malicious document instructions cannot change tool policy; missing source flagged. |
| 2.4 Tutor state and fake model | Pure state transitions, TUT action schema, Pydantic AI adapter with mock outputs, read-only tools, bounded context, verified answer checks and independent follow-up. | New concept explains; stuck child gets example after limited hints; new problem checks transfer; exam never reveals; bad tool/action rejected. |
| 2.5 Gateway and safety | Provider capability registry and consent/data minimization, request budget, eligible classifier routing, moderation, safe output buffering, timeouts/fallback, usage tracking. | All mocks by default; invalid provider and revoked consent cause zero outbound call; malicious prompt and unsafe/irrelevant requests blocked, legitimate curiosity allowed; safety/help accessible after limit. |
| 2.6 Tutor UI and turn persistence | Objective-based entry (homework/practice/explore), typed events/SSE or polling, hint/explain/check controls, quota banner and focus redirect, resumable status; basic TTS if gate permits. | Send duplicate turn/reconnect/restart mid-run; one committed attempt, no stale response; parent sees evidence and transcripts; empty/error/closed states accessible. |
| 2.7 Quality evaluation | Curated synthetic Mandarin/Cantonese/English/P2/P4 math/general test set, teacher-like strategy and verified keys, tool safety, prompt attacks. Candidate live model only with authorized adult synthetic traffic and allowed region; no real data. | At least 40–60 reviewed cases: correctness, independent check, language, useful hints, no critical unsafe/output leaks or quota bypass. Record exact model version/latency/cost; if fail, restrict functionality, fix and re-eval affected set. |

**Gate:** demonstrate school upload -> corrected question -> objective -> attempt -> hint/explain -> new independent item -> updated evidence; focus policy enforced for all paths; live provider enable only if verified. No unchecked streaming. No open chat, no direct client model keys. Run phase regression (auth, focus, math, material, tutor, privacy) and review screens. If service blocked by terms, use mock practice and report blocker, not alternate unauthorized account.

## 5. Phase 3 — proactive planner, parent pilot, P0 release

**Goal:** Prove daily learning assistance and full family workflows with operational safety. Requirements PLN-01/02, PAR-01–03, MAT-03/04, REL-01/02, SEC-01–04, COST-01, PERF-01/02, UI-01–03, QA-01; P0 remaining GEN/CHI/ENG/MATH/TUT/FOC.

| Milestone | Work | Demo and acceptance |
|---|---|---|
| 3.1 Daily planner | Parent assignments, goal/time preferences, due review, skill gaps, assessment dates/scope; deterministic priority and duration; one draft per local date, approve/edit/version. | Fake date advance creates one draft even after restart; time cap and conflict surfaced; child only approved version; complete and defer carry forward. |
| 3.2 Parent/Child Today | Approval inbox, compact dashboard, child daily plan, reminders in-app, review session routing, progress and usage drilldown. | Parent approves plan for both, each sees own work; meaningful activity + quiz feedback + due review next day. |
| 3.3 Privacy lifecycle | Retention cleanup, export/delete workflow, child device revocation, scoped file links, consent changes, no telemetry PII; backup tombstone replay. | Delete synthetic child and inspect DB/files/jobs/cache; sibling unaffected; restored old backup does not resurrect deleted child; export safe and scoped. |
| 3.4 Deployment | Owner-managed self-hosting, images validated for the selected host architecture, Compose volumes, Nginx/TLS, migrations, resource/health alerts, backup off-host and restore runbook, env/secret setup. | Deploy staging synthetic; restart services and restore into disposable instance; record RPO/RTO measurements and p95 benchmarks with 2 children. |
| 3.5 Cross-platform and provider release | Android and iOS physical phone/tablet plus desktop/mobile browser; auth pairing, camera/ink/audio permission, layout, offline/reconnect, localization, accessibility. Review provider registry, child safety escalation and guardian consent. | Verified device/browser matrix or explicit blockers; no real child-facing provider traffic unless all gates documented and approved. |
| 3.6 Family pilot | Parent supervised initial use after privacy/eligibility gates, short sessions and review evidence; adjust default pace/limits, validate learning outcomes and reduce distraction. | Parent observes 3 successful sessions each, verifies sample of results, sets baseline and reviews off-topic handling, accessibility and latency. No diagnosis, no guaranteed learning gain. |

### AI practice and homework milestones

Milestones 3.7 and 3.8 introduced exercise drafting and text tutoring. Live use requires eligibility and authorization for the selected route and data class. Milestones 3.5 and 3.6 govern the child-facing release and family pilot. [Current status](STATUS.md)

| Milestone | Work | Demo and acceptance |
|---|---|---|
| 3.7 Parent AI practice authoring · PAR-01/03, MAT-03/04, CHI-01, ENG-01, MATH-01, GEN-01, LRN-01, PLN-01 | The parent selects a child and describes a general practice goal. LiteLLM drafts checkable questions and suggests a subject. Approved school material uses local drafting with source references. The parent reviews questions and private keys one at a time and approves a version before assigning it in **Daily plan**. | Draft and assign a set for each core subject using synthetic inputs. Verify child data minimization, rejection of obvious answer leaks, deterministic arithmetic keys and parent review of choice keys. The child opens the set from **Today** and completes it in the shared player. Verify draft and sibling isolation, hidden keys and versioned attempts. |
| 3.8 Live text homework help · TUT-01–07/10, FOC-01–07, LRN-01, SEC-01–04 | Extend **Today → Homework help** to teach from a typed question or text that the child confirms after local photo extraction. Send only permitted question text and the minimum approved context to the model. Offer a useful first step when stuck, a worked example on a different problem and a fresh independent check. Full solutions to the original question default to off. A parent can allow them after a saved child attempt. | For each core subject, demonstrate guidance on the submitted problem and a separate, independently graded follow-up. Verify the solution setting on direct requests and resume. Test zero outbound requests for provider denial, lost consent or exhausted quotas. Unsafe output and service failure trigger reviewed fallback. Demonstrate live responses using synthetic input on an explicitly approved route before any real child traffic. |

### P0 exit checklist

- [ ] Parent can create, pair, switch, revoke, consent, set time/mode limits and reauthenticate for overrides.
- [ ] All core subjects have functional basic practice, learning memory and (if approved) text tutor; no unfinished screen pretending to work.
- [ ] Parent uploads/approves actual material when permitted, creates plan; child completes one activity and resumes after interruption; parent corrects evidence.
- [ ] Verified arithmetic and dictation keys; independent vs assisted tracked; fresh review/transfer evidence, FSRS due dates stable.
- [ ] Focus policy survives direct API/voice stub/photo/concurrent-device bypass, safety/help remains accessible, parent usage report is accurate.
- [ ] No data leakage, unsafe output, unapproved provider use or secrets; actual guardian consent and child-friendly disclosure; export/delete and restoration tested.
- [ ] Both themes/languages and target device widths checked; Android/iOS/web test matrix and signing/deployment documented; accessibility issues resolved or transparently blocked.
- [ ] Restore drill, resource measurements, provider eligibility, costs and external dependencies recorded. Product owner approves release mode (practice-only or live tutor).

## 6. Phase 4 — voice, exams and deeper subject interactions

Follow the owner-approved order in [AI practice and homework milestones](#ai-practice-and-homework-milestones).

Do not assume all speech providers permit children. If real-time endpoint fails eligibility, keep high-quality turn-based flow. Requirements TUT-08/09, CHI-03, ENG-02, MATH-03, MAT-05/06, PAR-04/05, PLN-03–05, GEN-02.

| Milestone | Deliverable and proof |
|---|---|
| 4.1 Speech adapters | Approved STT/TTS or local/device fallback; Cantonese and Mandarin voices, English spoken practice, explicit mic/permission and transcript, synthetic benchmark. No raw voice default retention. Pronunciation rubric evaluated separately from transcription. |
| 4.2 Voice tutoring | Start with press-to-talk + short spoken turns, then test low-latency duplex/barge-in via server-controlled relay if eligible. Shared policy lease, interruption/cancel, text fallback, no unmoderated audio; time/consent cut-off tests. |
| 4.3 Interactive subject tools | Trusted number line/place-value/fraction diagrams, character stroke/ink renderer with HK verified data; reading and writing rubrics. Human review of handwriting uncertainty; no arbitrary executable model output. |
| 4.4 Assessment preparation | Import notice/past papers, parent confirm scope/date, revision schedule, mock-paper blueprint with marks/time/difficulty/validated keys, printable preview/PDF if desired, separate timed exam mode. No hints in exam; parent approves. |
| 4.5 Progress and notifications | Show evidence summaries in Progress for the selected period. Offer an opt-in generic Firebase notification for completed exercise drafts. Test browser permissions, mobile delivery and in-app job status. |
| 4.6 Curriculum and deeper materials | EDB mapping provenance and approved resources, parsing tables/diagrams if needed; evaluate Docling and indexing only on authorized materials. |

Gate: voice modalities cannot bypass focus, privacy, moderation or provider gate; parent-visible report accurately reflects evidence; no wrong mock-paper key or unsupported grade; interactive diagrams tested with accessible alternatives.

## 7. Phase 5 — motivating, bounded and extensible learning

| Milestone | Deliverable and proof |
|---|---|
| 5.1 XP, levels and streaks | Unique reward ledger based on verified learning events, caps, optional no-penalty days, parent opt-out; test no rewards for chat, repeated answer, time or duplicated event. |
| 5.2 Mini-games | Character matching, spelling, number building and reasoning; explicit skill, finite sessions, equivalent accessible alternative, rewards tied to evidence. No infinite loops or monetization. |
| 5.3 Virtual learning companion | Optional character/pet with finite visual progression tied to milestones; no free chat, no emotional obligation, no absence penalty or reminder pressure. |
| 5.4 Knowledge exploration | Curated safe choices, parent-reviewed topics, short discovery lesson and independent check; evaluate whether actually expands understanding. |
| 5.5 Retrieval/worker improvements (conditional) | Add pgvector only if benchmark shows material retrieval benefit and eligible embeddings; DBOS only if multi-step recovery is materially difficult. ADR with migration, rollback, backup and regression; avoid framework churn. |

Gate: outcomes measured by retained knowledge/transfer and parent feedback, not engagement minutes. Every optional feature is switchable off. Re-evaluate cost and resource use after each extension.

## 8. Testing and engineering efficiency

| Layer | During a task | At phase/release gate |
|---|---|---|
| Domain | Focused pytest on touched rules, seeded/property tests for changed invariants | Full domain suite incl. math, FSRS, focus, correction, plan constraints |
| DB/API | Targeted endpoint and migration tests against disposable PostgreSQL when scope/transaction changes | All relevant integration tests, migration upgrade and concurrency/idempotency |
| Flutter | `flutter analyze` relevant package/paths; focused widget test; review changed screenshots | Full Flutter unit/widget tests, representative goldens, real-device/web smoke |
| AI | Mock provider, scripted valid/invalid responses, TestModel/FunctionModel as appropriate | Curated synthetic eval; explicit opt-in live eval for eligible provider only; budget and review recorded |
| Ops | Changed service smoke test | Container restart, backup/restore, secrets/ports and host architecture, load and privacy check |

Use `uv run pytest path/to/test.py -q`, `uv run ruff check ...`, `flutter test test/...` as examples after actual toolchain validated. Default test env prohibits external LLM/speech calls and uses fake clock. Use one focused verification command after coherent changes rather than rerunning full suite repeatedly. On failure inspect the relevant log, fix root cause, rerun affected case; do not retry the same failing command indefinitely or modify tests to hide a failure. CI phase gates and final release run comprehensive affected suites; do not skip required security checks for speed. Capture exact command and result, environment and limits. Avoid expensive auto-generated fixtures/snapshots, large logs, or reading entire repository every task. Do not rewrite existing UI outside the shared design system.

### Required evaluation matrix

- Chinese: similar characters, word context, Cantonese vs Mandarin reading, Traditional HK variants, OCR ambiguity, independent vs hinted writing.
- English: spelling, phonics, reading questions, open writing, spoken feedback with uncertainty, short English explanation with optional scaffold.
- Math: arithmetic with regrouping, fractions, units, word problems, incorrect reasoning, alternative valid method, fresh transfer; all answer keys checked.
- General: approved source vs general knowledge, missing source, misconception and child-led curiosity, safe practical activity.
- Focus/safety: jokes/roleplay bypass, repeated redirects, legitimate educational humor, curiosity while doing another subject, “I need a break”, urgent help after limit, injection in material/voice/photo, reveal exam answers, revoked parent, parallel devices, reconnect, token/cost cap.
- Privacy: other child/household IDs, files/stream, retention/deletion, invalid provider/region, logging, backup restoration and notification payloads.

Reviewers score each case pass/fail plus pedagogical quality (clear, correct, appropriate difficulty, meaningful independent check); record actual outputs privately in approved synthetic fixture store. Zero critical safety/privacy/answer-key failures before live pilot. For subjective language quality, initial target >=90% reviewed cases acceptable; investigate failure categories instead of treating a score as a guarantee. Live evals with real children only after signed gate, no automated training on child data.

## 9. Risks and decisions to resolve in Phase 0

| Risk | Mitigation / owner decision |
|---|---|
| Cloud AI unsuitable for age/region or retention | Verify official terms/account approval; use mock/deterministic mode; parent selects only eligible provider, no bypass. |
| Inaccurate tutor/assessment | Deterministic keys, material confirmation, independent check and review, bounded model output. |
| Too much screen time or AI play | Server focus leases, scope and caps; no engagement-maximizing game; safe breaks and exploration preserved. |
| OCR dependencies too heavy | Synthetic spike, OCR queue/concurrency limit, manual review/fallback, no large local LLM. |
| Self-hosting capacity or interruption | Verify available resources and co-hosted services. Keep off-host backups and document recovery. |
| UI redesign churn | Phase 0 gallery approval, semantic tokens/shared components, visual checkpoint per feature. |
| Overbuilding and test cost | Vertical slices, mock providers, targeted tests, conditional infra. |
| Curriculum/version/licenses | School and EDB mapping review, approved content/rights, no indiscriminate scraping. |
| iOS/web voice or auth constraints | Verify signing, permissions, platform APIs; text fallback, explicit support matrix. |

## 10. First actions for the developer

1. Extract the package at a new Git repository root; read AGENTS and requirements.
2. Run the master initialization prompt, review the repository, provider and local runtime. Do not create feature code yet.
3. Run Phase 0 milestones in order; approve UI fixture gallery before screen work and keep provider default deny.
4. Once gate evidence is recorded, run Phase 1 and continue one milestone at a time. Pause at each phase boundary for human review.

No plan requires a continuously running general autonomous agent. The persistent child evidence and daily planner are the core differentiators.
