# ADR 0001 · Application architecture and dependencies

**Status** · Proposed | **Date** · 2026-11-24

## Decision

Use one Flutter app with parent and child workspaces, typed API DTOs and platform adapters. Use a FastAPI modular monolith and one worker from the same Python image. PostgreSQL owns state, tenancy, jobs and the outbox. Use the domain boundaries in [system design §§1–2](../SYSTEM_DESIGN.md#1-architecture-and-decisions). Keep domain rules in ordinary Python and provider adapters injectable. Defer additional infrastructure until measured need and an approved ADR.

Run every tutor entry point and continuation through the same backend application guard, with current identity, objective, restrictive policy, lease, quotas and provider eligibility checked before outbound work. Recheck before releasing validated output or committing effects. Keep fixed help, break and finish paths available under the specified policy. Flutter renders permitted actions. Reference [ADR 0002](0002-provider-eligibility.md) and [ADR 0006](0006-learning-evidence.md) for provider and evidence boundaries.

## Dependency evidence

The table records candidates from the public registries on the review date. The Python candidates resolved from wheel metadata for CPython 3.12.9 on Windows x64 and the Linux ARM64 `manylinux_2_28` target. The Flutter candidates resolved together in a temporary Dart Pub dry run. Version numbers here reproduce the review inputs. The project pins await runtime checks and the first component manifests.

| Candidate | License and documented contract |
|---|---|
| Python 3.12, uv | Initial Python minor supported by the reviewed package metadata. uv is MIT or Apache-2.0. Use `uv.lock` and a locked sync once the backend exists. [Python 3.12 releases](https://www.python.org/downloads/release/python-3120/) · [uv repository](https://github.com/astral-sh/uv#license) · [uv lockfile](https://docs.astral.sh/uv/concepts/projects/layout/#the-lockfile) |
| FastAPI 0.165.0, Pydantic 2.14.4 | MIT. FastAPI exposes the OpenAPI schema for typed client contracts. Confirm stable operation IDs and public DTOs when the first snapshot is created. [FastAPI release](https://pypi.org/project/fastapi/0.165.0/) · [Pydantic release](https://pypi.org/project/pydantic/2.14.4/) · [OpenAPI metadata](https://fastapi.tiangolo.com/tutorial/metadata/) |
| SQLAlchemy 2.1.9, Alembic 1.20.1, Psycopg 3.3.9 | SQLAlchemy and Alembic are MIT. Psycopg and its binary wheel report LGPL-3.0-only. The binary extra resolved on both targets. Before image distribution, review bundled native library notices and update process, or use system `libpq` if justified. Use an async session per unit of work and explicit migrations. [SQLAlchemy release](https://pypi.org/project/SQLAlchemy/2.1.9/) · [Alembic release](https://pypi.org/project/alembic/1.20.1/) · [Psycopg release](https://pypi.org/project/psycopg/3.3.9/) · [Binary install](https://www.psycopg.org/psycopg3/docs/basic/install.html) |
| PostgreSQL | PostgreSQL License. Select a supported major and current minor on the local development runtime and qualify the deployment platform separately. `FOR UPDATE SKIP LOCKED` is documented for queue-like access. Test claims and recovery on PostgreSQL. [Support policy](https://www.postgresql.org/support/versioning/) · [License](https://www.postgresql.org/about/licence/) · [Row locking](https://www.postgresql.org/docs/current/sql-select.html#SQL-FOR-UPDATE-SHARE) |
| `pydantic-ai-slim` 2.73.0 | MIT. Prefer the slim package for mock-only work. Use `output_type`, scoped `RunContext` dependencies, `UsageLimits`, `TestModel` or `FunctionModel`, and `models.ALLOW_MODEL_REQUESTS = False`. Independently bound outbound retries, spend and cancellation at the gateway. SDK usage limits alone cannot guarantee a bound on transport attempts. Verify signatures on the selected version. [Release](https://pypi.org/project/pydantic-ai-slim/2.73.0/) · [Structured output](https://pydantic.dev/docs/ai/core-concepts/output/) · [Usage limits](https://pydantic.dev/docs/ai/api/pydantic-ai/usage/) · [Testing](https://pydantic.dev/docs/ai/guides/testing/) |
| `fsrs` 6.3.3, `firebase-admin` 7.8.0 | MIT and Apache-2.0 respectively. Keep both behind adapters and add them when their milestones need them. Firebase Admin pulls in Firestore and Storage dependencies. The app continues to use PostgreSQL and private files for persistence. [FSRS release](https://pypi.org/project/fsrs/6.3.3/) · [Firebase Admin release](https://pypi.org/project/firebase-admin/7.8.0/) |
| Flutter 3.50.0 / Dart 3.14.0, `flutter_riverpod` 3.5.0, `go_router` 18.1.4, `firebase_auth` 7.1.0, `firebase_messaging` 17.1.0 | Flutter is BSD-3-Clause. Riverpod is MIT. The router and Firebase plugins are BSD-3-Clause. Published SDK constraints admit the installed SDK. Native builds and platform permissions require separate validation. Firebase plugins enter when the relevant feature and gate call for them. [Flutter archive](https://docs.flutter.dev/install/archive) · [Flutter license](https://github.com/flutter/flutter/blob/master/LICENSE) · [Riverpod](https://pub.dev/packages/flutter_riverpod/versions/3.5.0) · [go_router](https://pub.dev/packages/go_router/versions/18.1.4) · [Auth](https://pub.dev/packages/firebase_auth/versions/7.1.0) · [Messaging](https://pub.dev/packages/firebase_messaging/versions/17.1.0) |

## Consequences

- Capture imports, a real PostgreSQL connection and migration, and native imports on the selected runtime before accepting backend pins. Commit each lockfile with its component manifest once verified. Keep transitive license and vulnerability review tied to the resolved lock. Install dependencies only when their milestones use them.
- Browser-native `EventSource` cannot set an Authorization header. Use authenticated REST polling as the initial fallback and validate a bearer-capable SSE transport before adopting it. Carry the reconnect cursor separately from credentials. [WHATWG EventSource interface](https://html.spec.whatwg.org/multipage/server-sent-events.html#the-eventsource-interface)

## Development database baseline

Release 1 uses a single Alembic baseline with revision `1`. Compose applies it to an empty database before starting the API and worker. Verify a fresh install on disposable PostgreSQL. [Fresh setup](../DEPLOYMENT.md#start-with-a-fresh-database)

## Flutter API and view models · 2026-11-26

Use Dio behind feature-specific Retrofit clients. Attach Firebase bearer credentials centrally, preserve request keys across ambiguous write failures and send approved binary payloads directly. Freezed and json_serializable produce the wire models from annotated sources. Regenerate the ignored Dart parts after cloning or editing annotations with `dart run build_runner build`. Track the package lock with the app.

Keep network and persistence access in feature data modules. Use `flutter_riverpod` for ordinary providers and widgets, and `hooks_riverpod` for views that use hooks. Tests inject fake dependencies and check the wire contract independently. [Retrofit](https://pub.dev/packages/retrofit) · [Freezed](https://pub.dev/packages/freezed) · [Riverpod code generation](https://riverpod.dev/docs/concepts/about_code_generation)

## Feature-first MVVM

Keep application startup, display preferences and dependency wiring in `lib/core/`. Routing and the workspace shell live in `lib/core/navigation/`, the identity session in `lib/core/session/`, shared UI in `lib/core/ui/` and authenticated transport in `lib/core/api/`. Auth, Settings, Learning, Tutor, Materials and Progress each own views, view models, repository contracts, service implementations and wire models. Keep mapping in repositories when the app model differs from its API contract.

Annotated Riverpod providers compose configuration, the Firebase credential service and one Dio transport. An identity session coordinates routing and workspace changes. It rejects in-flight results from an earlier workspace. Each feature uses its own repository contract with that shared transport. View models own loading, polling, pagination and save commands. Views render immutable state and handle input and navigation.

Cover services, repositories and view models independently and verify screen wiring with widget tests. Add a domain layer when a feature has substantial shared logic to extract. [Flutter architecture recommendations](https://docs.flutter.dev/app-architecture/recommendations) · [Riverpod provider testing](https://riverpod.dev/docs/how_to/testing)
