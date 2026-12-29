# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

EConnect is a tutor-student matching platform for offline English classes (Vietnamese: kết nối gia sư và học viên). Most docs, comments and UI strings are in Vietnamese. Monorepo:

| Path | What | Details |
|---|---|---|
| `client/` | Flutter app (Android, iOS, web, Windows) | [`client/CLAUDE.md`](client/CLAUDE.md) |
| `server/` | Python FastAPI backend | [`server/CLAUDE.md`](server/CLAUDE.md) |
| `docker/`, `scripts/` | Local infra (PostgreSQL 5433, pgAdmin 5050, MinIO 9000/9001) and dev helpers | `./scripts/dev-up.sh`, `./scripts/dev-down.sh` |
| `docs/` | Design and ops docs | index below |
| `.github/workflows/` | `ci.yml` (tests + analyze), `deploy-server.yml`, `build-app.yml`, `configure-cloud-run-domain.yml` | |

Local Postgres: `postgres` / `123456a@`, database `econnect`. pgAdmin: `admin@example.com` / `admin123`.

## How to work in this repo cheaply

- The client/server `CLAUDE.md` files hold the details; read only the one for the side you are changing.
- Find code by grepping, not by reading whole files. Several files are 1,500–2,800 lines (`server/routes/payments.py`, the big Flutter screens). Grep for the route, class or function, then read only that range.
- Feature `README.md` files under `client/lib/features/*/` describe each feature's flow. Read them before opening the feature's code.
- `.ignore` hides generated and platform files (`*.g.dart`, Xcode projects, icons/assets, local uploads) from Grep. Read them by path when you need them.
- `.claude/settings.json` blocks reading secrets (`.env`, `key.properties`, `*.jks`) and build output (`client/build`, `.dart_tool`, `venv`).

## Docs index

| Doc | Read when |
|---|---|
| `docs/README.md` | doc map, SDLC phases, which docs to update with a change |
| `docs/srs.md` | requirements (FR-/NFR-/BR- IDs) and business rules |
| `docs/hld.md`, `docs/dld.md` | architecture; API catalogue, state machines, jobs, config |
| `docs/features/fNN-*.md` | one feature's flows, screens, APIs, acceptance criteria |
| `docs/ui-design.md` | colors, type, components, WCAG rules |
| `docs/test-plan.md` | test levels, manual cases, traceability |
| `docs/routing.md`, `docs/erd.md` | client routes; database tables |
| `docs/deploy-gcp.md` | anything about production (GCP project `econnect-vht`): Cloud Run, Cloud SQL, secrets, Scheduler |
| `docs/scaling-roadmap.md` | capacity, pool sizes, instance counts |
| `docs/production-checklist.md` | release readiness |
| `docs/fcm-setup.md` | push notifications / Firebase |
| `docs/admin-operations.md` | admin API calls (payouts, refunds, complaints) |
| `docs/setup_guide.md` | first-time local setup |

## Rules that span both sides

- Pushing changes under `server/**` to `main` deploys production (`deploy-server.yml`). Client-only changes do not.
- Never print secret values (Secret Manager, GitHub secrets, `server/.env`, `client/.env.fcm`, `client/android/key.properties`). Pipe them straight into the command that needs them.
- API contract changes touch both sides: server route + pydantic schema, client repository + model, plus tests on each side.
- `max-instances × (DB_POOL_SIZE + DB_MAX_OVERFLOW)` must stay below Cloud SQL `max_connections`.
