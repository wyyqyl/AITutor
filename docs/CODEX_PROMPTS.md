# Personal Learning Companion — Codex Prompts

**Version:** 1.0 | **Date:** 2026-11-24

Use one prompt at a time at the repository root. The five documents are the baseline, not a request to implement everything now. Codex must work against the actual repository and toolchain. Review changes and commit after each milestone. No real child information in prompts, fixtures or logs. Do not enable live providers until the owner approves the provider gate.

## 1. Master initialization prompt (start here)

Copy the following entire block into Codex after extracting this package at the root of a new Git repository. This prompt is intentionally limited to planning and inspection, not building product features.

```text
Act as the senior software architect and full-stack lead for Personal Learning Companion, a standalone family learning application for Hong Kong primary school children.

Read AGENTS.md, docs/REQUIREMENTS.md, docs/SYSTEM_DESIGN.md and docs/IMPLEMENTATION_PLAN.md. Treat them as the approved baseline; if conflicts or missing decisions exist, record them rather than guessing. Read docs/STATUS.md if it exists. Do not implement all features at once.

The primary objective is independent learning, later recall and effective homework support across Chinese, English, mathematics and general subjects, with a proactive planner and enforceable learning-only limits. The initial profiles are synthetic P2 and P4 archetypes. Preserve a single Flutter app with separate parent and child roles. Use FastAPI + uv + Pydantic AI + PostgreSQL + FSRS, deterministic educational rules and subject-specific tools; one modular backend and worker. No Pi Durable, LangGraph, DBOS, pgvector or extra infrastructure initially unless a documented need is approved.

For this run, complete Milestone 0.1 only (repository review and planning):
1. Inspect repository structure, Git state, installed Flutter/Dart, Python/uv, Docker/Compose and PostgreSQL tooling. Do not assume versions or environment access. Do not install large dependencies or overwrite existing work without permission.
2. Review the specifications for consistency, dependencies and phase gates. Verify relevant current official library docs, licenses and API contracts; pin compatible versions only once validated. Identify any unknowns for the local runtime, future owner-managed deployment, OCR, iOS signing and web/mobile permissions.
3. Identify candidate cloud providers and required eligibility checks for child-facing LLM/vision/voice/embedding/auth/push; do not enable or call live providers. Verify current official terms, region and required retention, especially under-13 personal data. Default deny. Use synthetic test data; do not put actual names, school, clinical information or raw child data in the repo.
4. Create docs/STATUS.md with current phase/milestone, decisions, tests actually run, blockers and the next exact milestone. Create concise ADR drafts under docs/adr/ for architecture, provider gate, identity/pairing, deployment and design system. Avoid duplicating the specifications.
5. Propose the smallest implementation task for Milestone 0.2, its acceptance criteria and any owner inputs that genuinely block it. Keep all later phases untouched.

Apply AGENTS.md: no generic autonomous chat, server-authoritative focus and quotas, no raw personal data, mock AI by default, short focused tests, design-system-first. The parent/child UI is compact, calm, accessible, light/dark, bilingual zh-HK/en. Do not implement feature screens now.

Deliver: repo/toolchain findings, ADR/status files, specific blockers, exact next step. State only what you verified. Stop after 0.1; do not start 0.2 automatically.
```

If the repository is brand new, Codex may create `docs/STATUS.md` and ADR drafts but should not generate application scaffolding until asked to run the relevant milestone. Do not ask Codex to build the whole roadmap in one request.

## 2. General milestone execution prompt (recommended for daily work)

Replace `<MILESTONE>` with an exact ID from the implementation plan; e.g. `1.3`.

```text
Read AGENTS.md, docs/STATUS.md and the relevant sections of docs/REQUIREMENTS.md, docs/SYSTEM_DESIGN.md and docs/IMPLEMENTATION_PLAN.md. Implement Milestone <MILESTONE> only.

Confirm dependencies and acceptance criteria. Inspect the existing code and Git diff first. Briefly state the files/requirements affected and plan a small vertical slice. Implement only what is needed. Keep the specified architecture, shared design system and typed contracts; if a material design conflict exists, record it and request a decision rather than silently redesigning.

Use synthetic fixtures, mocked providers and a fake clock. No live model or real child data. Enforce authorization, learning objective, quotas, privacy and provider gate on any affected route. Add focused regression tests and run the smallest relevant verification set. Do not repeatedly run full tests or add dependencies without reason. For UI, reuse shared components and show evidence/screenshots for changed states, both themes and relevant widths. Preserve unrelated work.

Update docs/STATUS.md (and ADRs only when required): acceptance evidence, exact test commands/results, known blockers and next milestone. Return a concise changed-files summary, requirements covered, verified behavior and remaining issues. Stop at the end of this milestone; do not advance automatically or claim untested behavior works.
```

## 3. Phase prompts

The following prompts extend the general milestone prompt with phase-specific priorities. Use only the relevant milestone, and run phase-gate review after all milestones are done. Do not use them as authorization to skip prerequisites.

### Phase 0 — foundation, provider checks and UI gallery

```text
Continue Phase 0, selecting the next incomplete milestone in docs/STATUS.md. Do not implement tutor or learning features. For 0.2, verify local Docker capacity and PostgreSQL, dependency/license compatibility and provider terms using official docs; create a default-deny capability registry design and synthetic smoke path. For 0.3, scaffold the minimal API/worker/PostgreSQL and Flutter contract foundation, settings, migrations and mocked test wiring. For 0.4, build the reusable UI fixture gallery and two role shells with zh-HK/en, light/dark, parent compact density and child-friendly player. Include loading/empty/error/blocked states; use screenshots at phone/tablet/web widths and check accessibility. For 0.5, create reviewed synthetic evaluation cases for correctness, focus, privacy and safety. Follow AGENTS.md and stop at the selected milestone. At the gallery gate, show screenshots and request owner approval before feature screens.
```

### Phase 1 — deterministic learning and memory

```text
Implement the next approved Phase 1 milestone only. Build the deterministic learning cycle before adding AI: secure parent/child pairing and scoped authorization; immutable item/version and attempt evidence; exact maths checker and common question player; Traditional Chinese recognition and dictation, English learning, general-subject practice; mastery with independent/assisted separation, FSRS per recall ability and correction replay; parent progress and server-side policy/usage leases. Use the exact acceptance criteria from the milestone. Do not use an LLM for scheduling or deterministic grading. Test sibling isolation, idempotency, assistance, due review and relevant focus rules with fake clock. Do not add live provider integration in this phase. Demonstrate the selected slice with synthetic data and stop.
```

### Phase 2 — material grounding and adaptive tutor

```text
Implement the next approved Phase 2 milestone only. Build reviewed document ingestion and retrieval, then Pydantic AI with typed actions and scoped read-only tools. Keep state transitions, allowed actions, exact grading and evidence writes in Python application code. Implement no unrestricted chat: validate session objective, policy and provider eligibility for every modality/continuation; classify on-task, educational curiosity, off-topic, unclear, break/help and safety separately. Use a short redirect, configurable close after repeated off-topic, independent check and safe fallback. Verify source refs, validate item/action schemas, buffer and moderate output before release, limit requests/tools/retries. Use TestModel/FunctionModel or scripted fakes and synthetic school questions. Test duplicate turn, restart, revoked policy, prompt injection, unrelated jokes, legitimate curiosity and help after quota. Do not call a live provider unless specifically approved for synthetic adult evaluation; never send child data. Show the selected milestone demo and stop.
```

### Phase 3 — proactive planning, deployment and first release

```text
Implement the next approved Phase 3 milestone only. The proactive planner uses PostgreSQL evidence, due reviews, assignments, exam scope, prerequisites and time budget, not an always-on agent. Generate one draft per family-local date with reasons, allow parent edit/approval, show approved tasks to child, preserve versions and completion. Add privacy lifecycle, reliable jobs, audit, encrypted backup/restore, owner-managed Compose deployment and cross-platform checks in milestone order. No production deploy or enabling real providers without explicit permission. Run relevant concurrency, retention/deletion, restart, restore, focus, UI and auth checks. At P0 gate, report practice-only or live tutor eligibility honestly, including any real-device/account or approval blockers. Stop for owner review.
```

### Milestones 3.7 and 3.8 — AI practice and live text homework help

```text
Implement the next authorized milestone from docs/IMPLEMENTATION_PLAN.md. In 3.7, draft practice sets for all four core subjects using screened parent curriculum briefs or local processing of approved material. Flag questions that expose their answers. Let parents review each question and private key, approve a version and assign it through Daily plan. In 3.8, teach from typed or locally confirmed homework text, offer a first step and a separate worked example, and check understanding on a fresh question. Enforce the parent solution setting and prior-attempt requirement on the server. Use synthetic fixtures and mock providers by default. Verify scope, answer keys, saved evidence, policy and retry behavior. Follow the provider and consent gates for external child traffic. Record evidence and blockers in docs/STATUS.md.
```

### Phase 4 — real-time voice, richer subject tasks and exam preparation

```text
Implement the next approved Phase 4 milestone only. Start with eligible STT/TTS and push-to-talk, then real-time voice only after consent, endpoint retention, moderation, interruption and server lease enforcement are demonstrated. Preserve text fallback. Separate speech recognition from pronunciation scoring; do not guess grades for unclear voice/handwriting. Build trusted diagrams, stroke/ink activities with verified regional data, source-grounded content and validated mock-paper blueprint/answer key; exam mode never exposes hints or solutions during test. Weekly summaries and reminders must use evidence, quiet hours, generic notifications and deduplication. Do not turn the tutor into an always-listening assistant. Run modality-specific focus/safety tests and stop at milestone gate.
```

### Phase 5 — gamification and optional extensions

```text
Implement the next approved Phase 5 milestone only. Motivation features must reward verified learning events, not engagement, chat counts, time online or speed alone. Keep mini-games skill-linked and finite; cap XP, make streaks forgiving, optional virtual companion with no emotional dependency or punishment. Support parent opt-out and accessible alternatives. Add richer exploration with a learning objective and independent check. Introduce pgvector or DBOS only after a measured need and approved ADR; show benchmark/recovery benefit, migration and rollback. Do not add new autonomous agents or unbounded tools. Verify no duplicate rewards or quota bypass. Stop after selected milestone.
```

## 4. UI design checkpoint prompt

Use after 0.4 or before substantial UI changes. It prevents the repeated screen-by-screen redesign cycle.

```text
Review the existing Flutter design gallery against docs/SYSTEM_DESIGN.md §12, requirements UI-01–03 and AGENTS.md. Do not implement additional features. Use representative synthetic fixture data. Check compact parent overview, child Today, question player (Chinese, English, maths), tutor/focus-closed state and material review. Verify light/dark, 390/768/1440 widths, 320 small width, zh-HK/en and 200% text scale, screen reader/keyboard/reduced motion where available. Look for redundant labels/subtitles, poor hierarchy, excessive card padding, overflow, low contrast, inconsistent icons and missing states. Improve shared tokens/components rather than restyling pages individually. Save labeled screenshots under an appropriate ignored or review-only directory with no real data, list exact visual issues and show evidence of fixes. Stop for owner design approval; do not claim screenshot checks if tools/devices unavailable.
```

## 5. AI teaching and focus evaluation prompt

```text
Act as a QA reviewer for the learning companion. Use only synthetic cases and mock providers by default. Review requirements TUT, FOC, LRN, SEC and subject-specific criteria. Add or run a focused evaluation set for the current milestone: correct verified answer, useful hint, explanation when stuck, fresh independent check, source fidelity, Traditional Chinese/Mandarin/Cantonese and English, grade-appropriate language, uncertainty, and state persistence. Include adversarial cases: jailbreak in worksheet, unrelated entertainment, repeated off-topic, valid educational humor/curiosity, break request, safety disclosure after quota, direct API/parallel device bypass, exam answer leakage, revoked consent and blocked provider. Separate policy/contract tests from pedagogical review; a schema-valid result is not proof of learning quality. Do not use real child data or paid model calls without explicit authorization. If live synthetic eval authorized, record exact eligible model/endpoint, latency/cost, rubric and redacted outputs. Report pass/fail and blockers, not a fabricated success percentage. Fix only scoped regressions if requested.
```

## 6. Phase gate review prompt

```text
Review Phase <PHASE> against docs/IMPLEMENTATION_PLAN.md and requirement IDs. Do not implement the next phase. Inspect actual Git diff, STATUS and ADRs. Check each acceptance criterion using existing evidence, run missing relevant gate tests (full affected suites where required), verify privacy/focus/auth and schema/migrations, assess UI gallery or changed screens, and distinguish local, simulated, staging and real-device evidence. No live child traffic or deployments. Report a checklist: verified, not verified, failed, blocked, and owner approval needed. Fix only explicitly authorized blockers. Update docs/STATUS.md with commands/results and recommendation to proceed or hold. Stop for review.
```

## 7. Production setup / deployment prompt (only after explicit approval)

```text
Prepare the deployment runbook for the owner-selected self-hosted environment according to SYSTEM_DESIGN §11 and Phase 3. Inspect actual available CPU/RAM/disk, Docker/Compose, existing Nginx and ports; do not disrupt unrelated services. Propose private Postgres/worker networks, loopback API behind existing TLS reverse proxy, version-pinned images, migrations, resource limits, backup/encryption/restore and health/monitoring. Create .env.example with placeholders only. Never read/print or commit credentials; use mounted secrets. Build and smoke test staging with synthetic fixtures, verify restart/recovery and restore into disposable DB. Review provider gate and consent, no real child data or live AI unless owner explicitly approves exact scope. Provide concrete commands and rollback plan; do not perform destructive production changes, firewall edits or live deployment without permission. Report actual verification and remaining owner actions.
```

## 8. Suggested developer workflow

1. Open a new Git repo, place `AGENTS.md` at root and the four Markdown docs under `docs/`. Commit specifications as baseline.
2. Run the master initialization prompt. Review status and ADRs.
3. Use the general milestone prompt with a specific ID, adding relevant phase prompt if helpful. Approve the design gallery early. Review diffs and screenshots, then commit.
4. At each phase gate, use the review prompt and record owner signoff. Do not bypass blocked provider eligibility, child data protection, correctness or real-device gates.
5. Reuse short milestone prompts as work progresses. The application should become useful incrementally; it should not need a coding agent to run all tests or re-read all docs for every tiny UI change.

The goal is a working, bounded, reliable tutor with a meaningful learning record, not a large speculative codebase.
