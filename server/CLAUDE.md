# server/ — FastAPI backend

## Commands

```bash
cd server
python -m venv venv && source venv/bin/activate   # Windows: .\venv\Scripts\Activate.ps1
pip install -r requirements.txt
cp .env.example .env
uvicorn main:app --host 0.0.0.0 --port 8000 --reload   # Swagger at /docs
python seed.py                                         # sample admin, teachers, topics, classes
```

On Windows, `.\scripts\start-dev-backend.ps1` (from repo root) kills a stale uvicorn on port 8000 and starts cleanly.

**Tests** are integration tests against a real PostgreSQL database (`econnect_test`, auto-created on the local 5433 instance; override with `ECONNECT_TEST_DATABASE_URL`). If the DB is unreachable, tests are skipped unless `REQUIRE_TEST_DATABASE=true`/`CI` is set. Every test drops and recreates all tables (`tests/conftest.py`). Shared fixtures and builders live in `tests/helpers.py`.

```bash
pytest server/tests -q                                         # from repo root, as CI does
pytest server/tests/test_classes_integration.py::test_name -q
```

CI also runs `python -m compileall -q server` and `python scripts/check_backend_imports.py`. When adding a new route module, add it to `MODULES` in that script.

## Code map

| Area | Files |
|---|---|
| App wiring, router prefixes | `main.py` (`/auth`, `/upload`, `/classes`, `/profile`, `/users`, `/payments`, `/notifications`, `/locations`, `/health/live`, `/health/ready`) |
| Endpoints | `routes/<prefix>.py`. `routes/topics.py` exists but is **not** mounted |
| ORM models | `models/*.py` (`class_.py` = classes) |
| Request/response schemas | `pydantic_schemas/*.py` |
| Auth | `middleware/auth_middleware.py` |
| Schema migrations | `schema_sync.py` |
| Startup config checks | `runtime_checks.py` |
| DB engine and pool | `database.py` |
| payOS client, mock gateway | `payment_gateways.py` |
| Notifications | `notification_service.py` (inbox rows), `push_notification_service.py` (FCM), `notification_live_hub.py` (WebSocket fan-out) |
| Files | `gcs_client.py` (`minio_client.py` is legacy) |
| Background jobs | `job_runner.py` (in-process), `/payments/jobs/*` (external scheduler) |

`routes/payments.py` is about 2,800 lines. Grep `^@router\.` to jump to an endpoint. It is grouped as: payment requests (class-creation fee, join class), callbacks/return/webhook, mock checkout, admin retries (payout, creation-fee refund, booking refund), cancel and complaints, class summaries, confirm-teaching, then `/jobs/*`.

## Architecture notes

- **Schema management:** there is no Alembic. On startup (when `AUTO_INIT_SCHEMA` is true, the default) `Base.metadata.create_all` runs, then `schema_sync.sync_schema()` applies hand-written idempotent migrations (inspect the table, then `ALTER TABLE ... ADD COLUMN` for each missing column). **Adding a column to an existing model requires adding an `_ensure_*` step in `schema_sync.py`**, or existing databases won't get it. New models must also be imported in `main.py` and `tests/conftest.py` so the metadata includes them.
- **Config/safety:** `runtime_checks.py` validates env vars at startup. With `APP_ENV=production` + `STRICT_STARTUP_VALIDATION=true` it refuses dangerous configs (default secrets, mock payments, wildcard CORS). In development, CORS allows any localhost/127.0.0.1/10.0.2.2 port.
- **Auth:** JWT in the `x-auth-token` header (payload `{'id': user_id}`, HS256). Roles: `student`, `teacher`, `admin`. Admins are created via `POST /auth/create-admin` with the `x-admin-secret` header. Google sign-in (`POST /auth/google`) accepts ID tokens whose audience is in `GOOGLE_OAUTH_CLIENT_IDS`.
- **Payments:** payOS is the only real gateway. Mock mode (`PAYMENT_GATEWAY_MODE=mock`, `PAYOS_MOCK_MODE`, `PAYOS_PAYOUT_MOCK_MODE`) serves local checkout pages under `/payments/mock/...` and is what tests use. Teachers pay a class-creation fee before a class exists (`ALLOW_DIRECT_CLASS_CREATION=false` blocks the bypass through `POST /classes`). Students pay to join. Payouts to tutors, refunds and complaints are also here.
- **Background jobs:** `/payments/jobs/*` (protected by `JOB_SECRET`) notify upcoming classes, cancel underfilled classes (`CANCEL_UNDERFILLED_CLASSES_HOURS`, default 4), release eligible payouts and sync payout statuses. Production calls them from Cloud Scheduler; `INTERNAL_JOB_RUNNER_ENABLED=true` runs them in-process instead.
- **File storage:** outside production (unless `GCS_FORCE_REMOTE=true`), files are written to `LOCAL_UPLOAD_ROOT` (default `uploads/`, gitignored) and served at `/static/<folder>/...`. In production they go to GCS. Folders/buckets: `class-thumbnails`, `user-avatars`, `teacher-docs`, `class-materials`.
- **Notifications WebSocket:** `/notifications/ws` doesn't query per connection; `notification_live_hub.py` runs one batched poll per process and fans results out to every socket.
- **Tutor rating:** `teacher_profiles.rating_avg` is fully recomputed (mean of all `tutor_reviews.rating`, 1 decimal) on every review create/update. One review per student per paid, attended class, 0–5 stars.
