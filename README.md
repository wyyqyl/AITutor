# AI Tutor

One Flutter app for Android, iOS and web, with parent and child workspaces. [Project status](docs/STATUS.md)

## Local development

Set up the two Firebase files and `backend/.env` once. Start Docker Desktop, then run from the repository root. [Deployment guide](docs/DEPLOYMENT.md)

```powershell
cd app
flutter pub get
dart run build_runner build
flutter build web
cd ../backend
docker compose up -d
```

Open the site on the port set by `AITUTOR_API_PORT`, which defaults to `8780`. Sign in, add children in **Settings**, and create and assign activities in **Library**. [Account and feature walkthrough](docs/IDENTITY_DEMO.md)

## Targeted checks

From `backend/`:

```powershell
uv run --locked ruff check .
uv run --locked pytest -q tests/test_foundation.py
uv run --locked python -m app.openapi_snapshot --check
```

From `app/`:

```powershell
flutter analyze --no-pub
flutter test --no-pub test/identity_routes_test.dart test/gallery_test.dart
```

Regenerate the checked-in [OpenAPI snapshot](contracts/openapi.json) after an intentional contract change with `uv run --locked python -m app.openapi_snapshot` from `backend/`. Use the [evaluation baseline](docs/EVALUATION_BASELINE.md) for isolated provider and safety checks.

After editing API contracts or annotated view models, run `dart run build_runner build` from `app/` to refresh the generated sources.
