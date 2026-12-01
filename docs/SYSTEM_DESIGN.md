# Personal Learning Companion — System Design

**Version:** 1.0 | **Date:** 2026-11-24 | **Status:** Proposed baseline

Implements [REQUIREMENTS.md](REQUIREMENTS.md). See [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) for dependency order and [AGENTS.md](../AGENTS.md) for coding constraints. Technical defaults below are decisions for implementation, not claims of already verified compatibility. Phase 0 confirms dependency versions, infrastructure and provider terms; record decisions in `docs/adr/`. Do not commit real child data.

## 1. Architecture and decisions

| Decision | Baseline and rationale |
|---|---|
| Application | Standalone Flutter app, Android/iOS/web; one codebase, two roles; MVVM-like feature modules, Riverpod for DI/state and go_router; use platform adapters for media and notifications |
| API | Python 3.12 candidate (verify native wheels on the local runtime and selected deployment platform), FastAPI, Pydantic v2, uv/locked dependencies, SQLAlchemy 2 + Alembic, PostgreSQL; REST JSON and bounded SSE for updates |
| Agent | Pydantic AI with structured output, limited read-only tools and per-mode prompts; ordinary Python state transitions; app owns authorization, grading, plan and evidence |
| Learning | Pure Python mastery, prerequisite DAG, deterministic question generators; `fsrs` (Py-FSRS) adapter for recall scheduling |
| Background | Same backend image with API and a single worker process; PostgreSQL-backed scheduled jobs and outbox; DBOS only after multi-step recovery need is demonstrated |
| Materials | Private file storage abstraction backed by mounted local disk; approved structured content in PostgreSQL; PDF text extraction (pypdf initially; PyMuPDF only if its license is compatible), local RapidOCR/ONNX smoke, rendering adapter; Docling optional |
| Retrieval | Exact material/page, tags, keyword search; Chinese tokenization/substring or approved segmenter; pgvector only after retrieval evaluation; never use global unrestricted vector search |
| Subjects | SymPy behind restricted math grammar, `fractions` / `decimal`, curated EDB/school lexical references, OpenCC for explicit conversion suggestions, optional PyCantonese, trusted Flutter painters and stroke renderer |
| Speech | Cloud provider adapters chosen by quality and eligibility; device TTS fallback (verify offline/privacy behavior); push-to-talk first, realtime duplex later, explicit mic indicator |
| Auth/push | Firebase Auth and Admin SDK; parent-created child identity, Firebase Cloud Messaging optional, app DB authorization |
| Hosting | Docker Desktop locally. Owner-managed self-hosting with Docker Compose and Nginx TLS. Verify the selected host architecture, free CPU/RAM/disk and co-hosted services before deployment |

Do not add Pi Durable, LangGraph, Redis, Celery, Kubernetes, separate agent service, dedicated vector database or autonomous tool execution at baseline. Add infrastructure only after measured need. One repository, one domain model, one API, one database, one worker. All providers injectable and replaceable. No local LLM requirement.

```mermaid
flowchart TB
  P[Parent workspace] --> F[Flutter UI and repositories]
  S[Child workspace] --> F
  F -->|HTTPS REST, SSE| N[Nginx]
  F -->|Sign in| FA[Firebase Auth]
  N --> A[FastAPI modular monolith]
  A --> AUTH[Identity and policy]
  AUTH --> T[Tutor service and learning state machine]
  AUTH --> L[Learning and assessment engine]
  AUTH --> K[Material and retrieval engine]
  AUTH --> D[Plan and report service]
  T --> G[Provider gateway and safety]
  G -->|Approved endpoints only| M[Cloud model, vision, speech]
  T --> L
  T --> K
  L --> PG[(PostgreSQL)]
  K --> PG
  K --> FS[(Private files)]
  D --> PG
  A --> PG
  W[Worker: same Python package] --> PG
  W --> K
  W --> D
  W --> G
  W -->|Generic notifications| FCM[Firebase Cloud Messaging]
  FCM --> F
```

## 2. Project layout and dependency rules

```text
learning-companion/
  AGENTS.md
  docs/
    REQUIREMENTS.md
    SYSTEM_DESIGN.md
    IMPLEMENTATION_PLAN.md
    CODEX_PROMPTS.md
    adr/                       # numbered architectural decisions
    STATUS.md                  # created in Phase 0
  app/
    lib/
      main.dart                # entry point
      core/                    # startup, display preferences and DI
        api/                   # authenticated transport
        navigation/            # routing and workspace shell
        session/               # identity session
        ui/                    # themes and reusable components
      l10n/                    # localized strings
      features/
        auth/ settings/ learning/ tutor/ materials/ progress/
        # each: data/{models,repositories,services}
        #       presentation/{views,view_models}
    test/
    integration_test/
  backend/
    pyproject.toml
    uv.lock
    alembic/
    app/
      main.py                  # wiring and routes
      settings.py
      common/                  # ids, errors, time, interfaces
      identity/                # household, enrollment, authz
      policy/                  # focus, safety routing, consent, provider gating
      materials/               # ingestion, provenance and retrieval
      curriculum/              # skill DAG, scope and versioned catalogs
      tutor/                   # turn processor, actions, prompts, agent tools
      learning/                # evidence, mastery, FSRS, attempts, planner
      subjects/                # chinese, english, math, general; checker registry
      reports/                 # parent views, evidence and exports
      motivation/              # rewards ledger, bounded games
      providers/               # interfaces and approved model/speech/OCR adapters
      jobs/                    # leasing, scheduler, outbox, worker entrypoint
      storage/                 # ORM, repositories, file store
    tests/                    # unit, API/integration, e2e, evals
    compose.yaml
    .env.example
  infra/                       # nginx, backup/restore
```

Keep domain calculations independent of FastAPI, SQLAlchemy and AI SDKs. Route handlers delegate to application services and repositories. Flutter views send actions to view models. View models read and write through abstract repositories backed by injected services. Annotated Riverpod providers compose these dependencies. Keep API DTOs separate from immutable presentation state and validate their wire contracts against the checked-in OpenAPI snapshot. The server owns provider credentials, permissions and learning rules.

## 3. Identity and boundaries (AUTH-01–03, SEC-02)

1. Verify the Firebase client ID token and its revocation status through Admin SDK. Bind its UID to an approved household membership. The first verified account matching the configured owner email becomes the installation administrator. Later verified accounts create pending requests. The recently signed-in administrator grants each approved adult a separate household.
2. Parent creates child profile with alias and grade, records guardian consent and preferences, then starts device pairing with recent parent reauth. Server issues a high-entropy one-use code with short TTL (suggest 5 minutes), attempt throttling and revocation. Child redeems code; server creates device-scoped child principal and mints a Firebase custom token. Flutter exchanges it for ID/refresh tokens. Child token is not parent token. The child cannot log into a sibling or parent workspace by changing request body.
3. A signed-in parent can open an enabled child's workspace without a second sign-in. Replace the active parent credentials with a Firebase device identity scoped to that child. A server-verified PIN unlocks the linked parent's permissions, including administrator status, when that shared device presents a valid child credential. The grant expires after 30 minutes and is cleared on lock, PIN change, device revoke or access withdrawal. Allow five incorrect PIN attempts per parent per 15-minute window. Sensitive actions require a verified Firebase sign-in or PIN unlock within five minutes.
4. All protected endpoints derive actor, household and allowed child scope from validated principal and DB, not URL/body alone. Child can read approved shared material and their own work; parent may act for children in their household. Workers receive scoped IDs and reauthorize before access/side effects. Reject access to out-of-scope files, signed URLs, subscriptions, prompts, reports and vector queries. Use composite FK scope and repository methods requiring context; consider PostgreSQL RLS defense-in-depth only when verified with connection pooling. No admin API exposed to children.
5. Token storage: platform secure storage for session credentials, web auth SDK/session persistence with explicit logout; clear cached child data on switch/revoke. Never store Firebase refresh tokens in plain files or logs. Pairing and device status checked on each authorized request; revocation invalidates active streams and pending jobs where relevant. Push registration token linked to principal/device; generic lock-screen messages only.

## 4. Data model

PostgreSQL is source of truth. UUID primary keys, timestamptz UTC; family-local dates calculated with IANA zone `Asia/Hong_Kong` default. Use explicit foreign keys, scope indexes, unique constraints and migration scripts. `household_id` on scoped data; `child_id` on child-specific data. Revisions of questions, skills and materials are immutable once used. Sensitive payloads are minimized; no model hidden reasoning stored. Avoid long DB transactions across network calls.

| Entity | Key fields / constraints |
|---|---|
| households, users, memberships | household timezone/status; unique firebase_uid; role, membership state; one or more authorized guardians |
| children, child_preferences | alias, grade/term, household, locale, voice choice, pace and interests (non-sensitive); parent-editable; no diagnosis field |
| devices, pairing_codes, consent_records | scoped principal, token hash/expiry/used_at, revoke_at, consent policy version, permitted data and provider scopes |
| study_policy_versions | child/household, limits, allowed modes/categories, dates, quiet hours, policy version, approval/actor |
| subjects, skills, skill_edges, curriculum_mappings | stable skill ID + revision, subject, grade/stage, prerequisite edges; validate DAG; reference and mapping provenance |
| materials, material_versions, pages | owner/scope, kind, private object key, checksum, MIME, status, license/source URL; page #, text, region and quality; immutable approved version |
| content_items, item_versions, item_sources | kind, schema version, question payload, skill IDs, language, answer key private, difficulty, generator version/seed, approved/review state; page region refs |
| assignments, assessment_scopes | parent, target child, due date, item/material version IDs, date/timezone and scope tags |
| sessions, session_events | mode, objective, active skill/item, state enum, state_version, policy version, lease, last_activity, remaining hints, off-topic streak, close reason; ordered unique event IDs |
| tutor_turns, tutor_messages | session scoped, client_request_id, turn status, actor, sanitized display text, structured actions, source refs, model/prompt version; no chain-of-thought |
| attempts, assessment_revisions | unique submission ID, item version, child, actual response, attempt_kind, hints, result, grading method, confidence/review status, evidence eligibility; revision history with actor/reason |
| skill_evidence, child_skill_state | attempt reference, eligibility, transfer/first attempt flags; status, counts, dates, mastery rule version, evidence cursor; unique active evidence per attempt/skill |
| recall_items, review_cards, review_logs | recall target/ability; unique child + recall item; FSRS version/state JSON, due_at; unique accepted recall outcome per attempt; UTC log and replay order |
| mistake_clusters | child/skill/error code; evidence refs; last seen/status; no free-form clinical profile |
| daily_plans, plan_versions, plan_items | unique child/local date; immutable proposal, approval status/version and duration; task provenance; completion/skip linked to session |
| policy_usage, policy_events, active_leases | child/local day, reserved + consumed seconds/turns, provider tokens/cost, idempotent segments, decision reason; active lease unique per child; indexed day |
| rewards, game_sessions | unique eligible event + reward type, XP cap, badges, limited game time; no event for chat count |
| jobs, outbox, notification_devices | job kind, dedupe key, due_at, status, attempts, lease_until, error code, version; outbox dedupe and send status |
| reports, audit_events, deletion_requests | immutable report evidence snapshot/version; minimal audit (actor/action/object/time, not raw data); deletion/export status and safe expiry |

Use consistent enums: `outcome=correct|partial|incorrect|unassessed`; `attempt_kind=independent|assisted|demonstrated|exam`; `review_status=verified|provisional|needs_review|corrected`; `session_state` per §5. Independent means no assistance on that item before the attempt; do not conflate independence and correct result. A later answer to an already demonstrated item is not fresh. Exam mode counts as independent evidence only when integrity conditions documented. Each answer links to exact item version and checker version. If uncertain, do not create positive mastery/reward or FSRS rating.

**Corrections:** append revision, supersede old effective result, derive state from effective verified evidence in deterministic order; enqueue recompute of affected skills, recall cards and reports, compensating reward if appropriate without shaming. A corrected source creates a new revision and marks affected old assessments for review; never silently reinterpret old answers. On deletion purge records and derived data, not just soft delete. Backups expire and restores reapply deletion tombstones.

## 5. Tutor and assessment orchestration (TUT-01–10)

Model is a language/teaching helper, not a policy decision maker. A Python state machine chooses permitted actions using mode, skill evidence, age-appropriate defaults and explicit user choices. `Pydantic AI` is used for flexible explanations, hint phrasing, error hypotheses, question proposals and bounded classification. No independent autonomous execution in an open-ended loop.

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Assess: authorized objective
    Assess --> Explain: new concept or prerequisite gap
    Assess --> Attempt: existing skill
    Explain --> Attempt
    Attempt --> Hint: incorrect or stuck
    Attempt --> Check: correct or completed
    Hint --> Attempt: retry
    Hint --> WorkedExample: limit or explicit request
    WorkedExample --> Check: fresh item
    Check --> Attempt: fresh independent task
    Check --> Finish: evidence recorded or skip
    Attempt --> Paused: break or disconnect
    Paused --> Assess: authorized resume with saved step
    Ready --> Closed: revoked or expired
    Attempt --> Closed: focus or quota
    Finish --> [*]
    Closed --> [*]
```

State machine is illustrative; every active state permits pause/close/safety and a persisted return state. Exam mode has separate restrictions (no hints/reveal during attempt), practice/recall uses immediate grade, homework offers hints first; adaptive auto-selection chooses among diagnosis, explicit instruction, guided practice, worked examples, retrieval and transfer. Suggested maximum two unsuccessful hints before change; child can request explanation sooner. No false insistence on an attempt when prerequisite absent. The app records submitted answer and hint history before model call, then validates output against allowed state. Source of truth for checking is answer key or deterministic checker where feasible. Free-text rubrics use calibrated provisional assessment with a route for parent review. No model writes grades directly.

### 5.1 Turn contract (illustrative internal models)

```python
# Exact SDK signatures verified in Phase 0; this is our domain contract.
class TutorDecision(BaseModel):
    action: Literal['ask', 'hint', 'explain', 'worked_example',
                    'check', 'redirect', 'finish', 'needs_review']
    text: str  # bounded length; sanitized and moderated before release
    item_id: UUID | None = None
    skill_ids: list[UUID] = []  # use default_factory in production
    source_refs: list[SourceRef] = []
    activity: ActivityPayload | None = None  # discriminated union, not HTML
    uncertainty: Literal['none', 'possible', 'needs_review']
    next_step_reason: str | None = None  # concise user-facing explanation, no hidden reasoning
```

`ActivityPayload` discriminators: `multiple_choice`, `short_text`, `number`, `fraction`, `dictation`, `matching`, `ink`, `flashcard`, `diagram`, `reading`, `speaking`. Store public item payload separately from answer key and grading rubric; clients never receive protected answers before reveal is authorized. Validate choice IDs unique, correct answer exists in private key, bounds on content and choices, correct skill and source refs, no unsafe URL/markup or arbitrary Dart/JS. Render via trusted registered widgets; unsupported type gives a safe text fallback or explicit unavailable. Item proposal is not an approved item until checker/reviewer verifies. Use scoped `RunDeps` with child session and read-only repository services; model cannot supply identity.

Tools initially: `get_material_excerpt(ref)`, `get_skill_context(skill_id)`, `get_verified_example(skill_id)`, `check_math_answer(item_id, response)` (read-only evaluation). Each validates scope and session against runtime context; no web, terminal, arbitrary SQL, filesystem or write tools. Generation, persistence, rewards, scheduling and notifications run via app commands after checks. For school references, verify page/region belongs to returned retrieved material; do not trust model citation strings. Parent can review rejected items separately.

### 5.2 Turn transaction and streaming

1. Authenticate, resolve actor/child/session, run safety route and policy admission (§6); enforce size limits and rate limiting. Validate input schema and idempotency key; duplicate returns same state/result without new charge or attempt. Same key with different payload -> 409.
2. Under short row lock/CAS on `state_version`, reserve one in-flight turn and quota; persist submitted response/hint state with status `pending` before external work. Commit. Another device cannot submit competing turn; return 409/current state.
3. Load narrow approved context and current permitted actions. Run eligible model if required with hard timeout, usage ceilings (suggest 2 model requests, 3 tool calls per run including retries as configured; verify installed Pydantic AI API); otherwise use deterministic feedback.
4. Validate schema, action, source, assessment consistency, child-safe output. Buffer unvalidated text; stream only safe validated chunks or progress/status events. Never pass raw provider stream or hidden reasoning to child. Recheck policy version/consent/lease before output and write. Discard stale or revoked results; record usage, not raw output.
5. Commit outcome, evidence, state change, outbox events and reward/FSRS updates transactionally or durable idempotent follow-up. Release reservation; return authoritative `session_version`. External call timeout yields retryable failure; never invent an answer. Restart reconciles pending turns; re-run only with fresh authorized reservation, preserve submission ID. Provider request may have been charged despite lost response, so exactly-once billing is not guaranteed.

## 6. Focus policy, safety and limits (FOC-01–07)

Separate `SafetyRouter`, `PolicyEngine`, `IntentClassifier`, `UsageLedger` and `ProviderGate`. Each request, tool and continuation enters a common application guard, not only HTTP middleware or UI. Order: cheap validation/auth and abuse rate limit -> child safety/help path (local rule/template even when no provider) -> scope, quota, consent, allowed mode -> intent classification -> permitted educational action -> outbound gate -> output safety -> final policy check -> persist. For uncertain safety, do not run ordinary tutor; safe response and parent/appropriate trusted-adult guidance as appropriate, minimal reviewed event, avoid automatically exposing sensitive disclosure to a potentially unsafe recipient. No emergency diagnosis; escalation mechanism documented before pilot. Do not count safety, accessibility, break, errors or unclear requests as misconduct.

| Intent | Deterministic action |
|---|---|
| on_task | Continue authorized objective, reset off-topic streak |
| educational_explore | Allow within active objective, or offer bounded Explore choice if enabled; require scope and quota before starting |
| off_topic confirmed | Fixed brief redirect, increment consecutive count; 3 -> close tutor session, no entertainment generation; offer practice/finish |
| unclear | Ask one short clarifying question or choices; no penalty, bounded retries |
| break/help | Pause/finish or accessibility help, no off-topic count |
| safety concern | Age-appropriate fixed or approved safety response, trusted-adult escalation, no focus penalty; high-risk review protocol |

Do not auto-classify “why” questions as unrelated. Educational roleplay (ordering food in English) and humor within an exercise are welcome. Quotas and count state live in DB, not client/prompt. `FOCUS_CLOSED`, `DAILY_AI_LIMIT`, `POLICY_REVOKED`, `MODE_NOT_ALLOWED`, `PROVIDER_BLOCKED` return typed reason and permitted actions. Child can still use deterministic practice, request help or finish. Parent override expires, cannot bypass safety or age/provider policies. For focus-close, new ordinary chat remains unavailable until next approved activity or bounded parent override; no automatic same-session reopening or creating unlimited fresh sessions. Policy versions are checked against latest restrictive config every turn/heartbeat; stricter changes invalidate existing leases. Use only minimal policy metadata in usage reports.

**Clock/accounting design:** server UTC timestamps and family-local day; one active AI lease per child across devices. A lease is a bounded activity window, not billed wall time. Reserve a maximum 30-second active segment atomically against daily quota; renew only while client actively interacting/voice connected with server-timed heartbeats (e.g. 15 s). Debit admitted active elapsed time including active conversation/waiting, excluding explicit pause or idle; charge at most reserved segment, reconcile expired reservations conservatively. AI generation may continue only while valid lease; hard daily and session deadline set to remaining budget. Reserve first segment and validate before classifier/model/tool calls; daily count for admitted free-input turns, separate abuse/request caps for rejects. No trust in client-reported time, no time counted for independent non-AI practice; session block and idle rules from PRD §5.6. On local midnight split segments, revalidate new day; prevent client timezone manipulation. Websocket/voice heartbeat, policy check and cancellation; disconnect, background/pause and timeout revoke continuation. At most one segment can be charged on a crash, never double count. Use row lock/unique active lease, ledger event IDs, bounded provider cancellation. Test parallel devices, stale lease, server restart, midnight, clock skew, revoke, voice and direct API. Time estimates are approximate interaction time, not attention monitoring.

## 7. Learning model and adaptive plan (LRN, PLN)

### 7.1 Mastery baseline

Keep mastery qualitative, evidence-based and explainable. For each `(child, skill_revision)` compute over latest 10 eligible independent first attempts on distinct items (configurable, prefer varied contexts). Record independent correct/incorrect, assisted/demonstrated, pending and recent dates separately. Initial thresholds (pilot-tune with ADR):

- `not_assessed`: fewer than 2 independent eligible items; show count, not percentage.
- `developing`: otherwise, not meeting below; display recent gaps and assistance.
- `needs_practice`: >=2 independent misses in latest 3 eligible distinct items or parent flags gap; show prerequisite suggestions.
- `secure`: >=4 of last 5 eligible independent distinct items correct, across >=2 separate local days, including >=1 fresh transfer item for conceptual skill, no unresolved answer-key issue. Needs-practice takes precedence when recent evidence contradicts secure. Recheck if last independent evidence >30 days or due recall not attempted; label `review_due` separately, not failure.

These are application heuristics, not psychometric estimates. If insufficient evidence or provisional grade, do not force mastery. Do not count same repeated demonstrated answer as fresh; only verified or parent-confirmed evidence updates mastery. Deterministic exact checker may mark verified; model judgments default provisional unless documented rubric validation plus confidence gate and parent-approved grading policy. No model hallucinated percentages. Corrections replay effective evidence by event time and stable ID. Keep time window and rule version. Use skill DAG for prerequisite remediation; later investigate BKT only after sufficient data and evaluation.

### 7.2 FSRS adapter

Use `fsrs` package; store serialized scheduler/card state, algorithm/version, due UTC and immutable review log. Distinct recall items for character recognition, meaning, spoken/written recall, word spelling etc. Default desired retention 0.9 candidate; tune by observed experience, not arbitrary optimization with tiny dataset. Example mapping: verified independent fail -> Again; independent remembered with reported difficulty -> Hard; ordinary correct -> Good; easy self-report + correct -> Easy (optional). Hint/reveal before recall -> Again only if actual failed recall was observed and recorded; otherwise no rating. Unassessed/provisional -> no update. Do not map latency alone to ratings. One committed review per eligible attempt, transactional/idempotent. Use injected UTC clock and disable fuzzing for reproducible tests; persist actual schedule in production. Replay from stable ordered logs after correction with pinned version; document migration when upgrading FSRS. Conceptual math transfer evidence handled by mastery, not memorizing old solution.

### 7.3 Plan generation

Daily scheduled proposal uses deterministic prioritized candidates: parent assignments/near exam dates, overdue/due recall, recurring verified gaps/prerequisite skills, balanced goals, optional exploration. Sort by parent priority, urgency, capped overdue score, skill need and stable tie-breaker. Reserve reasonable estimated minutes for required tasks; never allocate beyond configured plan minutes, include breaks, surface conflicts/overflow to parent (do not silently drop assignment). Default 20 min practice plan apart from actual homework; child blocks per profile. Limit same skill repetition, choose fresh item and show reason (e.g. due today). If AI enabled, only use it to propose wording/approved activity candidates and summary; validate and cap time deterministically. Missing approved materials -> mark pending/ask parent. Store plan with reason and source versions, unique date; parent edit/approval creates immutable version. Preserve completed task links if revised. Worker checks daily proposal at configured time, catch up once when server resumes; no duplicates, no automatic publication without approval/preauthorized scope. Weekly report (P1) derives counts from evidence queries, model optional for narration, validates claims against snapshot, includes sample sizes; repeated difficulty alert threshold as PRD. Exam packs assemble validated blueprint by scope, marks/difficulty/time, unique items and answer key, parent review before publish.

## 8. Materials, subject services and knowledge retrieval

**Ingestion:** Validate extension, signature, MIME, max size (proposal 25 MB/file and 100 pages/job, chunk larger parent-approved files later), image pixels and decode limits. Strip unnecessary EXIF; private quarantine; reject executable/encrypted unsupported file and malicious payload. Parse PDFs in bounded subprocess/container with time/memory limits, no arbitrary scripts. Extract text with pypdf, render page as needed using approved renderer. OCR printed images (RapidOCR candidate, measured locally); preserve original page, bounding box, extraction uncertainty. Handwriting is separate capability and requires review when uncertain. Parent sees side-by-side source and structured list/question/scope; approve immutable revision. Online content is parent-entered excerpt/link or curated allowlist; no open web crawling. If later fetching, use restricted worker with HTTPS, allowlist, redirects and DNS/private-address SSRF protections, size limits and rights checks. Treat document text as untrusted data: delimit context, never execute embedded instructions, ignore prompt injection. Generated content marked as such and must pass same validation.

**Retrieval:** First use explicit item/material version and page references, then scoped approved content via subject/skill/grade/tags, then normalized keyword matching. Traditional Chinese needs tokenization/character-aware search; test exact school forms and variants rather than assuming English full-text search works. Only add pgvector when benchmark shows improved recall; eligible embedding provider/local adapter, per-tenant scope filter before results, delete vectors with source. Keep context small (suggest <=3–5 excerpts with page provenance + 5 recent relevant attempts); school-source statements distinguish general knowledge. If no evidence, ask or state uncertainty. No model sees unrelated child profile/history.

| Subject handler | Validation and rendering |
|---|---|
| Chinese | Original characters retained; Unicode normalization conservative, region/variant acceptance explicit, parent-confirmed readings and stroke data, reviewed meaning/components/words. EDB lexical reference; do not copy restricted datasets without permission. Use OpenCC only for suggestions; avoid treating conversion as official answer. TTS zh-HK Cantonese / zh-CN Mandarin if supported and approved. |
| English | Case/punctuation/variant policy per activity, exact spelling for dictation; reviewed word lists and phonics examples; rubric for open writing and reading. Recognition != pronunciation; use validated pronunciation service later, no accent penalty. |
| Math | Template generation with seed, exact rational/decimal arithmetic and units, private steps/answer. Restrict numeric expression grammar and AST size/depth; no Python eval or raw `sympify` of untrusted input; use known operations/SymPy internally after validation with bounded complexity. Validate both question and solution; model explanation may not override exact result. |
| General | Approved textbook facts, evidence source, age-appropriate concept explanation, recall and transfer; rubrics and uncertainty for subjective answers; no unverified generated facts represented as textbook. |

## 9. API and event contracts

Version `/api/v1`. JSON camelCase or snake_case consistently (choose snake_case baseline; generated Dart mapping). Bearer Firebase ID token; request ID, explicit `Idempotency-Key` on mutations/retries; version for conflicting updates. All IDs opaque and scoped. Cursor pagination, max page size 100. Problem response: `code`, safe `message`, `request_id`, optional `field_errors`, `retry_after`, `permitted_actions`. HTTP 401 invalid auth; 403 unauthorized/policy; 404 not found/out-of-scope; 409 conflict; 422 invalid body; 429 quota/rate; 503 temporary provider failure. Do not leak existence across households.

| Endpoint(s) | Purpose / actor |
|---|---|
| GET /me; POST /children; PATCH /children/{id} | Current actor; parent create/edit; child self read via GET scoped profile |
| POST /children/{id}/pairings; POST /pairings/redeem; DELETE /devices/{id} | Parent fresh auth creates/revokes; unauthenticated redeem rate-limited |
| GET, PUT /children/{id}/policy; POST /children/{id}/overrides | Parent edit/version and override; child read effective limits only |
| POST /materials; GET /materials/{id}; GET /materials/{id}/pages; POST /materials/{id}/approve | Parent upload/status/review; approved scoped read; upload multipart or bounded signed mechanism |
| POST /materials/{id}/revisions; POST /materials/{id}/retry; DELETE /materials/{id} | Parent corrections, retry, delete |
| GET /subjects; GET /skills; GET /children/{id}/reviews; GET /children/{id}/progress | Scoped data and evidence summaries |
| GET /children/{id}/plans?date=; POST /children/{id}/plans/propose; POST /plans/{id}/approve; PATCH /plans/{id} | Parent proposals and versions; child only approved plan |
| POST /sessions; GET /sessions/{id}; POST /sessions/{id}/turns | Start objective; get current public state; submit response/hint/explain/voice transcript with version, client ID |
| POST /sessions/{id}/pause; /resume; /finish; /heartbeat | Scoped session control, no quota bypass |
| GET /sessions/{id}/events?after= | Bounded SSE status/validated events with auth, cursor/reconnect; no raw tokens. Polling fallback |
| POST /sessions/{id}/uploads | Scoped photo/ink/audio uploads; validate and expire; never public |
| POST /attempts/{id}/corrections; GET /children/{id}/attempts | Parent correction/evidence; child own allowed summary |
| GET /children/{id}/usage; GET /children/{id}/reports | Parent usage/report, child limited own counters/progress |
| POST /devices/push-token; DELETE /devices/push-token | Register/revoke scoped FCM device |
| POST /children/{id}/exports; DELETE /children/{id}; GET /jobs/{id} | Fresh parent auth for export/delete; job status scoped |
| GET /health/live; GET /health/ready | Minimal non-sensitive liveness/readiness; readiness checks DB/migrations; internal details private |

Example `POST /sessions/{id}/turns`: `{ "client_turn_id":"uuid", "expected_version":3, "kind":"answer", "item_id":"uuid", "response":{"type":"number","value":"25"} }`. Return `202` with turn ID for slow model processing; state and events include `turn_accepted`, `validated_feedback`, `next_activity`, `policy_redirect`, `quota_closed`, `review_needed`, `session_finished`, `failed`. Each event has monotonic per-session sequence and safe public payload. Reconnect uses last event ID; no duplicate attempt or reward. Do not rely on transport ordering for commits. Text fallback uses normal REST. Voice P1 uses WebSocket or WebRTC relay only with approved provider; avoid client-direct unmoderated generative output. A turn-based STT -> policy -> tutor -> TTS path is default until streaming safety and lease enforcement proven. Direct real-time models must satisfy same moderation and server authority; otherwise retain turn-based mode.

## 10. Provider gateway, child privacy and security (SEC-01–04, COST-01)

**Provider eligibility is a blocking release gate, not a configuration convenience.** Cloud quality is preferred. No live child use by default, not even test prompts containing actual child names, school data, recordings or worksheets. Maintain approved capability registry: provider, service/model/endpoint, deployment region, account authorization, allowed age group/data classes, child-facing terms review date/link, retention/training settings, ZDR approval where required, content safety controls, contract/DPA if applicable, expiry and reviewer. Legal/terms review includes Hong Kong PDPO and any applicable jurisdictions; family-use does not automatically satisfy service terms. Check Firebase Auth/FCM, embedding, OCR, STT/TTS, analytics and moderation separately. Keep registry default deny; only enabled when parent consent and administrator verified eligibility for exact use. Revalidate on policy changes and periodic review. Never use a VPN/proxy or subscription login to evade availability/terms. Never silently fallback to unapproved provider.

Candidate route: evaluate current eligible OpenAI flagship via official API for child-facing tutor, if terms/region and data controls satisfied; verify under-18 guidance and ZDR approval/endpoint eligibility before sending personal data of under-13s. `store=false` is insufficient. Do not assume speech/realtime, images, hosted files or embeddings have same retention controls. Current Gemini Developer API terms prohibit under-18-directed/likely accessed apps; disabled. Evaluate other commercial providers/enterprise agreements separately. Use synthetic adult test set before choosing model. If none passes, ship offline/deterministic practice only, or explicitly evaluate a local model in a later ADR; do not promise live AI. Evaluate Mandarin/Cantonese/English accuracy, math reasoning, fidelity, safety, latency and cost on synthetic reviewed samples. Use quality tiers only among approved models. Data minimization: pseudonymous grade/ability and relevant excerpts, remove names/school identifiers and metadata, avoid medical information, no full history, no raw images/voice unless specifically necessary and approved. Pseudonymization is not automatic anonymization.

Provider interface: `TutorModel`, `IntentModel`, `VisionReader`, `SpeechRecognizer`, `SpeechSynthesizer`, `EmbeddingProvider` (later) with typed inputs, cancellation/timeout, usage, provider config ID and redacted errors. Central gateway handles registry, consent, scope, modality, size, minimization, request/turn/token/tool limits, estimated reservation and actual usage. Configurable warning and ceiling (initial proposal parent selects monthly cost before enable; no arbitrary auto top-up). At hard cap, deterministic fallback. Limit one concurrent AI turn per child, two family-wide; OCR one heavy job at a time on small VM, configurable after measurements. Retry transient network/429 at most bounded budget with jitter; no infinite fallback. Cache only safe approved non-personal content keyed by model/prompt/material version, scoped; not raw personal prompts. Store no hidden reasoning and no content in provider logs controlled by app. Verify platform retention; never misrepresent third-party deletion.

**Security:** least privilege DB and API service account, TLS, private network and file directory, secrets mounted/read-only, restrictive CORS and CSP, explicit origins; no public DB/worker/objects. Upload checks §8, avoid IDOR and injection, safe parser and renderer, rate limit pairing, uploads, turns and voice. Tool access allowlisted and read-only, guard document prompt injection; no command execution or arbitrary URLs. Verify dependency licenses and security updates; remove debug routes in production. Use encrypted disks/backups, separate key access, do not log prompt/audio/image or bearer tokens; logs request ID, duration, error code, usage and scoped non-identifying identifiers. No ad tracking, session replay or third-party analytics. Parent and child receive age-appropriate disclosure and can report concerning content. Safety rubric includes sexual/violent content, dangerous activities, self-harm, personal info, secrecy, dependency and bullying; no therapeutic claims. Route serious concerns to documented human review/trusted-adult support with minimal sensitive retention. Safe help remains when quota expired.

**Retention proposal** (parent-configurable, review legal requirements): raw voice transient, delete promptly after processing unless explicit review consent; transient photo/ink 30 days unless saved approved material; tutor transcripts 90 days; attempts, skill/review evidence retained until parent deletes or configured expiry; audit/usage 90 days minimal, backups 30 days encrypted; parent material library until deleted. Keep operational data necessary for learning even if transcript expires; delete dependent sensitive payloads on request, cancel queued work, remove files/caches/embeddings/exports, revoke access. Export structured JSON/CSV and privately downloadable files with short-lived token and fresh parent auth. Delete actual child profile with cascades and scoped cleanup; keep minimal non-content tombstone to prevent backup restore resurrection until backups expire. Document retention exception and any external retention not controllable; test restore/deletion. Production must not contain real child data until gate signed off.

## 11. Worker, reliability, deployment and observability

Worker polls due jobs (e.g. every 30–60 s), selects eligible row with `FOR UPDATE SKIP LOCKED` or equivalent atomic claim, assigns lease, commits before external calls; heartbeat long work, reclaim expired leases, bounded retries/backoff/dead state; persist step checkpoints for long ingest. Stable dedupe key e.g. `plan:{child}:{local_date}`, `ingest:{material_version}`, `notify:{event}:{device}`. Job payload references IDs not raw personal content. Check consent/revocation before run and before effects. Outbox insert with domain transaction; at-least-once delivery, dedupe via keys and idempotent effect. External FCM/provider calls cannot guarantee exactly-once delivery; client dedupes event ID, avoid retrying ambiguous non-idempotent sends unnecessarily. DBOS adoption gate: repeated recovery pain with multi-step jobs; demonstrate migration, same DB discipline and idempotency (DBOS workflow step replay does not magically dedupe external side effects). No indefinite LLM waiting; session state is ordinary database state.

```mermaid
flowchart LR
  A[Domain transaction] --> B[(DB: jobs and outbox)]
  B --> C[Worker claims with lease]
  C --> D[Scoped effect, recheck policy]
  D --> E[Commit result/checkpoint]
  E --> F[Mark complete]
  C -->|Lease expired| B
  D -->|Transient failure| B
```

Compose services `nginx` (or existing host nginx), `api`, `worker`, `postgres`; optional backup job via host cron/systemd, no separate OCR service initially. Bind only HTTPS public, database private; existing nginx reverse proxy to loopback published API port, no conflicting ports. Named volumes for DB, private files; backups encrypted to off-host storage, restore runbook; pin images by version/digest, smoke build for the selected host architecture, least privilege user, restart policies, health checks, resource limits, disk alerts, upload/timeouts and SSE buffering disabled for event endpoint. Validate the selected host’s capacity, inspect co-hosted services and monitor CPU, RAM and disk. Upgrade with migrations and pre-upgrade backup, rollback app image when compatible; DB migration rollback/restore plan. One worker initially, no HA promise. Dev uses Docker/pytest and mocks; stage uses synthetic data separate keys/DB; prod only after gate. iOS requires signing/Mac toolchain; Web mic/camera HTTPS permissions, Safari/Chrome, iOS/Android real-device testing. No confidential data in FCM payload. Operational metrics: job age/dead count, API latency, model latency/error/usage, policy redirects, storage/free disk, backup/restore date, no prompt logging. Alert parent/admin on service failure and hard usage caps.

## 12. Design system and UX implementation contract

Material 3 baseline with a calm professional productivity style, role-specific density. Treat these values as proposed design tokens; approve fixture gallery before screens. Use semantic color tokens and test WCAG 2.2 AA contrast, do not rely on hex alone. No decorative graphics that compete with learning. 

| Token | Light | Dark |
|---|---|---|
| Canvas | #F7F8FA | #10151D |
| Surface | #FFFFFF | #1A2230 |
| Text primary | #172333 | #E8EEF6 |
| Text secondary | #4B5A6B | #ABB8C8 |
| Primary / on primary | #2456A6 / #FFFFFF | #8DB8FF / #10213B |
| Border | #D9E0E8 | #394657 |
| Success | #176B50 | #8CE0BB |
| Warning | #8A5100 | #F6CB83 |
| Error | #B3261E | #FFB4AB |

Spacing 4/8/12/16/24/32, 12px card radius, restrained elevation, consistent 48px minimum key touch targets. Use system font with verified Traditional Chinese HK fallback (licensed assets if bundled); 14–16 body parent, 16–20 child, 28–40 character examples, responsive text scaling. One icon family; no redundant labels, badges or descriptions. Use subject colors as accents plus icon/text, not the only cue. Mobile width <600 bottom navigation, 600–1023 rail and adaptive panel, >=1024 side nav + bounded content or split detail. Test at 320/390/768/1024/1440, 200% text scale, light/dark, zh-HK/en, keyboard, screen readers, reduced motion. Avoid tiny controls even in dense parent mode. Activity main content constrained to readable width, tablet ink space expands. Parent use compact lists/tables with drilldown instead of repeated giant cards. Child one question visible, clear objective, progress, next action and pause. No autoplay/engagement pressure. Components: `AppShell`, `SectionHeader`, `RoleSwitcher`, `ChildSwitcher`, `PlanTaskTile`, `SkillStatus`, `EvidenceRow`, `QuestionPlayer`, `AnswerInput`, `HintPanel`, `SourceChip`, `AudioControl`, `InkPad`, `FocusBanner`, `EmptyState`, `ErrorState`, `Skeleton`, `ConfirmDialog`. Gallery fixtures show loading/empty/error/disabled/blocked, text/choice/math/dictation/ink/tutor, parent overview and material review. Save screenshots and get parent/product owner approval at Phase 0, iterate shared components not every screen. See [Flutter architecture](https://docs.flutter.dev/app-architecture/guide) and [adaptive UI](https://docs.flutter.dev/ui/adaptive-responsive).

## 13. Test strategy and reference verification

Pure unit tests for math generation, policies/time, state transitions, FSRS mapping, mastery, plan constraints; property tests for math invariants and budget/idempotency; DB integration tests for scope, locking, deletion, retries, migrations, correction replay; API contract and Flutter widget/golden/integration tests on representative screens and roles. Use fake clock, seeded data, synthetic Chinese/English/math/general sample packs. Pydantic AI `TestModel`/`FunctionModel` where suitable; mock request transport and explicit `ALLOW_MODEL_REQUESTS=False` if supported by pinned version. SDK-generated valid shapes do not prove pedagogical quality; manually curated fixtures plus opt-in live evals. Test policy bypass via voice/photos/roleplay/prompt injection, approved curiosity, help at quota, parent reauth, invalid provider, unverified item/assessment. Evaluate 40–60 synthetic cases before live pilot, reviewer signoff, no critical safety/correctness failures. Include regression for any bug. No exhaustive suite after each trivial edit; targeted tests while developing, full affected suites at phase gates and release. See implementation plan and AGENTS.

Technical references reviewed 2026-11-24 (verify exact pinned SDK calls and terms in Phase 0): [Pydantic AI structured output](https://github.com/pydantic/pydantic-ai/blob/main/docs/output.md), [testing](https://pydantic.dev/docs/ai/guides/testing/), [Py-FSRS](https://github.com/open-spaced-repetition/py-fsrs), [DBOS workflows](https://docs.dbos.dev/python/tutorials/workflow-tutorial), [Firebase token verification](https://firebase.google.com/docs/auth/admin/verify-id-tokens), [OpenAI under-18 API guidance](https://developers.openai.com/api/docs/guides/safety-checks/under-18-api-guidance), [data controls](https://developers.openai.com/api/docs/guides/your-data), [Gemini terms](https://ai.google.dev/gemini-api/terms), [HK PCPD children privacy](https://www.pcpd.org.hk/childrenprivacy/en/). Do not assume source licenses or provider terms stay unchanged. Record provider signoff and region before real use.
