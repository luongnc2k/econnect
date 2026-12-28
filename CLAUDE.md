# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

EConnect is a tutor-student matching platform for offline English classes (Vietnamese: kết nối gia sư và học viên). Most docs and comments are in Vietnamese. Monorepo:
- `client/` — Flutter app (Android/iOS/web)
- `server/` — Python FastAPI backend
- `docker/` — Docker Compose for local infrastructure (PostgreSQL, pgAdmin, MinIO)
- `scripts/` — Dev helper scripts
- `docs/` — routing, ERD, deploy (GCP Cloud Run), payOS/FCM setup, admin operations, production checklist

## Commands

### Infrastructure

```bash
./scripts/dev-up.sh     # start PostgreSQL (5433), pgAdmin (5050), MinIO (9000/9001)
./scripts/dev-down.sh
```

Local Postgres credentials: `postgres` / `123456a@`, database `econnect`. pgAdmin: `admin@example.com` / `admin123`.

### Server

```bash
cd server
python -m venv venv && source venv/bin/activate   # Windows: .\venv\Scripts\Activate.ps1
pip install -r requirements.txt
cp .env.example .env
uvicorn main:app --host 0.0.0.0 --port 8000 --reload   # Swagger at /docs
python seed.py                                         # sample admin, teachers, topics, classes
```

On Windows, `.\scripts\start-dev-backend.ps1` (from repo root) kills a stale uvicorn on port 8000 and starts cleanly.

**Tests** are integration tests against a real PostgreSQL database (`econnect_test`, auto-created on the local 5433 instance; override with `ECONNECT_TEST_DATABASE_URL`). If the DB is unreachable, tests are skipped unless `REQUIRE_TEST_DATABASE=true`/`CI` is set. Every test drops and recreates all tables (`tests/conftest.py`).

```bash
pytest server/tests -q                                         # from repo root, as CI does
pytest server/tests/test_classes_integration.py -q
pytest server/tests/test_classes_integration.py::test_name -q
```

CI (`.github/workflows/ci.yml`) also runs `python -m compileall -q server` and `python scripts/check_backend_imports.py`. When adding a new route module, add it to `MODULES` in that script.

### Client

```bash
cd client
flutter pub get
flutter pub run build_runner build --delete-conflicting-outputs   # after changing @riverpod providers
dart analyze                                                      # lint (flutter_lints), run in CI
flutter test
flutter test test/login_screen_test.dart
```

Run-time config is passed via `--dart-define`:
- `SERVER_URL` — backend base URL. If omitted, `core/constants/server_constant.dart` defaults to `10.0.2.2:8000` on Android emulator, infers from the browser origin on web, else `127.0.0.1:8000`. **Required for release builds.**
- `ENABLE_MANUAL_TEST_MOCKS=true` — enables mocks in `lib/testing/manual_test_mocks.dart`.
- `FCM_*` — Firebase push config. `client/scripts/run-dev.sh` reads these from `client/.env.fcm` (copy from `.env.fcm.example`).

## Architecture

### Client

Feature-first under `lib/`: `core/` (theme, router, network, providers, localization, shared widgets) and `features/<feature>/{model,repositories,viewmodel,view}`. Several features have their own `README.md` describing their flow.

- **State:** Riverpod, mostly `@riverpod` code-gen (`*.g.dart` files are committed). `pubspec.lock` is gitignored, so Riverpod packages are pinned exactly (3.2.1 / annotation 4.0.2 / generator 4.0.3) to match the committed generated code, and CI pins Flutter 3.44.9. Upgrading Riverpod (3.3+ changed `runBuild` to return `WhenComplete`) requires re-running build_runner.
- **HTTP:** shared `Dio` from `core/network/dio_provider.dart` (base URL from `ServerConstant`). Repositories return `Either<AppFailure, T>` (`fpdart`), which viewmodels unwrap.
- **Auth:** token in `SharedPreferences` under `x-auth-token`, sent as the `x-auth-token` header. `main.dart` restores the session through `GET /auth/`. Global user is `CurrentUserNotifier`. Google sign-in uses `POST /auth/google`.
- **Routing:** `go_router`, all routes in `core/router/app_router.dart`. See [`docs/routing.md`](docs/routing.md) before adding screens.
- **Notifications:** REST inbox (cursor pagination) + WebSocket (`/notifications/ws?token=...`, with platform-specific transports via conditional imports `*_io.dart` / `*_web.dart` / `*_stub.dart`) + FCM push.
- **Localization:** custom `core/localization/app_language.dart`. Widget tests wrap in helpers from `test/localized_test_utils.dart`.

### Server

FastAPI + SQLAlchemy + PostgreSQL. Routers are registered in `main.py` with prefixes `/auth`, `/upload`, `/classes`, `/profile`, `/users`, `/payments`, `/notifications`, `/locations`, plus `/health/live` and `/health/ready`. `routes/topics.py` exists but is **not** mounted in `main.py`.

- **Schema management:** there is no Alembic. On startup (when `AUTO_INIT_SCHEMA` is true, the default) `Base.metadata.create_all` runs, then `schema_sync.sync_schema()` applies hand-written idempotent migrations (inspect the table, then `ALTER TABLE ... ADD COLUMN` for each missing column). **Adding a column to an existing model requires adding an `_ensure_*` step in `schema_sync.py`**, or existing databases won't get it. New models must also be imported in `main.py` and `tests/conftest.py` so the metadata includes them.
- **Config/safety:** `runtime_checks.py` validates env vars at startup. With `APP_ENV=production` + `STRICT_STARTUP_VALIDATION=true` it refuses dangerous configs (default secrets, mock payments, wildcard CORS). In development, CORS allows any localhost/127.0.0.1/10.0.2.2 port.
- **Auth:** `middleware/auth_middleware.py` verifies the JWT from `x-auth-token` (payload `{'id': user_id}`, HS256). Roles: `student`, `teacher`, `admin`. Admins are created via `POST /auth/create-admin` with the `x-admin-secret` header.
- **Payments (`routes/payments.py`, `payment_gateways.py`):** payOS is the only real gateway. Mock mode (`PAYMENT_GATEWAY_MODE=mock`, `PAYOS_MOCK_MODE`, `PAYOS_PAYOUT_MOCK_MODE`) serves local checkout pages under `/payments/mock/...` and is what tests use. Teachers pay a class-creation fee before a class exists (`ALLOW_DIRECT_CLASS_CREATION=false` blocks the bypass through `POST /classes`). Students pay to join. Payouts to tutors, refunds, and complaints are also handled here.
- **Background jobs:** `/payments/jobs/*` endpoints (protected by `JOB_SECRET`) notify upcoming classes, cancel underfilled classes (`CANCEL_UNDERFILLED_CLASSES_HOURS`, default 4), release eligible payouts, and sync payout statuses. They can be called by an external scheduler, or run in-process by `job_runner.py` when `INTERNAL_JOB_RUNNER_ENABLED=true`.
- **File storage:** `routes/upload.py` uses `gcs_client.py`. Outside production (unless `GCS_FORCE_REMOTE=true`), files are written to `LOCAL_UPLOAD_ROOT` (default `uploads/`) and served at `/static/<folder>/...`. In production they go to Google Cloud Storage. Folders/buckets: `class-thumbnails`, `user-avatars`, `teacher-docs`, `class-materials`. `minio_client.py` is a legacy MinIO helper with the same interface.
- **Notifications:** `notification_service.py` writes inbox rows. `push_notification_service.py` sends FCM pushes. The `/notifications/ws` WebSocket doesn't query per connection: `notification_live_hub.py` runs one batched poll per process and fans the results out to every connected socket.
- **Tutor rating:** `teacher_profiles.rating_avg` is fully recomputed (mean of all `tutor_reviews.rating`, rounded to 1 decimal) on every review create/update, not adjusted incrementally. One review per student per paid, attended class, 0–5 stars.

Deployment: `.github/workflows/deploy-server.yml` deploys the server to Google Cloud Run (see `docs/deploy-gcp.md`). Capacity limits and the planned scaling steps are in `docs/scaling-roadmap.md`. Rule: `max-instances × (DB_POOL_SIZE + DB_MAX_OVERFLOW)` must stay below Cloud SQL `max_connections`.
