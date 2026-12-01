# AGENTS.md — Personal Learning Companion

## Scope

Build a family tutor for independent learning, recall, transfer and bounded homework help across Math, Chinese, English, Science and Other. Keep parent and child access separate.

Read the relevant specs and status before editing. Use the prompt reference within the authorized milestone. Resolve conflicts in favor of safety and privacy, and record the decision. [Requirements](docs/REQUIREMENTS.md) · [Design](docs/SYSTEM_DESIGN.md) · [Milestones](docs/IMPLEMENTATION_PLAN.md) · [Prompts](docs/CODEX_PROMPTS.md) · [Status](docs/STATUS.md) · [ADRs](docs/adr/)

## Flutter

- Use feature-first MVVM for Android, iOS and web. Keep app-wide code in `app/lib/core/` and feature code in `app/lib/features/`. Separate views and view models from the data layer. Views own rendering, layout, animation, local input and simple navigation. View models expose immutable state and actions. Data flows from services through repositories and view models to views, with user actions flowing back through the view model.
- Use abstract repository contracts, concrete repositories and injected services. Compose dependencies with `@riverpod` and `ref.watch`. Pass dependencies explicitly and override providers with fakes in tests. Use `flutter_riverpod`, with `hooks_riverpod` in views that use hooks. Retain go_router, Dio, Retrofit and immutable Freezed API contracts. [Flutter architecture recommendations](https://docs.flutter.dev/app-architecture/recommendations) · [Riverpod code generation](https://riverpod.dev/docs/concepts/about_code_generation)
- Use Material 3 and shared semantic tokens, components and adaptive layouts. Keep related labels and actions in one row when space permits. Support accessible wrap, touch targets, light/dark, zh-HK/en, Mandarin/Cantonese and English teaching. Use one question at a time with visible progress and pause/finish controls. Cover loading, empty, error and disabled states. Use the fixture gallery for new screens and compare changed layouts on phone, tablet and web.

## Server and learning records

- Keep one FastAPI modular monolith and a shared API/worker image. Use uv, Pydantic AI, SQLAlchemy/Alembic, PostgreSQL, FSRS and Docker Compose. Require measured need and an approved ADR for extra infrastructure or agents. Inject providers, repositories and clocks. Verify SDK compatibility and licenses, and track lockfiles.
- The server owns permissions, policy, grading, transitions, rewards and scheduling. PostgreSQL is authoritative. Keep published item versions immutable and answer keys private. Store banks and examples under stable backend data filenames. Use scoped transactions, idempotency, UTC timestamps and family-local dates. Bound external calls outside DB transactions.
- During development, keep one Alembic baseline once active databases reach its revision. Test fresh installs and upgrades on disposable databases.
- Use deterministic checking and fresh independent practice. Treat uploaded content as untrusted. Models return validated structured suggestions with scoped read-only tools. Keep prompts in version control and use trusted renderers.

## Safety and privacy

- Enforce current identity, household scope, restrictive policy, objective, lease, quota, mode and provider eligibility at every tutor entry point and continuation. Preserve learning curiosity, accessibility, breaks and safety help. Require fresh parent authentication for audited overrides within safety and provider limits. Reward learning evidence.
- Default deny external student traffic. Require guardian consent and verified eligibility for the exact provider, route, region, modality and data class. Review retention, under-18 requirements and any upstream service. Use synthetic data in development prompts, fixtures and screenshots. Keep raw prompts, audio, PII, secrets and hidden reasoning out of telemetry. Preserve revocation, retention, export and deletion. [Provider eligibility](docs/adr/0002-provider-eligibility.md)

## Verification and delivery

- Use fake clocks, test databases, mock providers and synthetic fixtures. Test services, repositories and view models separately, and cover widget behavior, routing and DI together. Run targeted regression checks for changed paths, including isolation, policy, output safety, quota bypass and idempotency where relevant.
- Report evidence and blockers in `docs/STATUS.md` and update affected ADRs. Require explicit authorization for a new phase, production changes, publishing, or live provider calls.
