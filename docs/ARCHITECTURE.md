# MYTRACK Architecture Documentation

## 1. System Components

1. **Backend (`backend/`)**: Cloudflare Workers (TypeScript) + Cloudflare D1 (SQLite).
   - Handles authentication, device registration, location ingestion, status monitoring, and location history APIs.
2. **Web Dashboard (`web/`)**: Static/SPA frontend hosted on Cloudflare Pages using Leaflet.js + OpenStreetMap.
3. **Android Tracker (`mobile/`)**: Android client responsible for GPS acquisition, foreground service tracking, local offline queue, and idempotent sync.

## 2. Database Schema (v1.0)

Follows ERD MYTRACK v1.0 (`backend/migrations/0001_initial_schema.sql`):
- `users`
- `devices` (includes `manufacturer TEXT` nullable column in addition to ERD fields to satisfy FR-02)
- `device_credentials`
- `tracking_sessions`
- `location_points` (unique `(device_id, idempotency_key)` for FR-07 idempotent sync)
- `device_status`
- `device_settings` (unique `device_id` for 1:1 device configuration)
- `user_sessions` (added in `0002_user_sessions.sql` for revocable Bearer token sessions per FR-01)

## 3. Phase 1 Acceptance Criteria

- [x] Modular directory structure (`backend/`, `web/`, `mobile/`, `docs/`)
- [x] Cloudflare Workers + D1 configuration (`wrangler.toml`)
- [x] D1 migration applies cleanly without errors
- [x] `GET /api/health` verifies Worker + D1 connectivity
- [x] Automated tests pass

## 4. Phase 2 Acceptance Criteria (Authentication & Device Registration)

- [x] User registration (`POST /api/auth/register`), login (`POST /api/auth/login`), logout (`POST /api/auth/logout`), and profile (`GET /api/auth/me`)
- [x] PBKDF2-SHA256 password hashing with random salt and SHA-256 hashed revocable tokens
- [x] Device registration (`POST /api/devices`), listing (`GET /api/devices`), detail (`GET /api/devices/:id`), revocation (`POST /api/devices/:id/revoke`), deletion (`DELETE /api/devices/:id`), and device auth check (`GET /api/device/me`)
- [x] Cross-user isolation and revoked-token rejection verified by automated tests

## 5. Phase 3 Acceptance Criteria (Tracking Engine)

- [x] Location ingestion & batch offline sync (`POST /api/device/locations`) with `idempotency_key` deduplication
- [x] Device status reporting (`POST /api/device/status`) preserving unknown (`null`) values per FR-05
- [x] Device settings sync (`GET /api/device/settings`, `PUT /api/devices/:id/settings`)
- [x] Tracking session lifecycle (`POST /api/devices/:id/sessions/start`, `POST /api/devices/:id/sessions/stop`)
- [x] Flutter Android tracker structure (`mobile/`) with SQLite offline queue, exponential backoff, and Android location/foreground-service manifest permissions

## 6. Phase 4 Acceptance Criteria (Web Dashboard & Overview API)

- [x] `GET /api/dashboard/overview` and `GET /api/devices/:id/overview` returning summary counts, latest location with staleness detection, latest device status (preserving unknown `null` fields), and settings
- [x] Minimalist responsive Web Dashboard (`web/index.html`, `web/styles.css`, `web/api.js`, `web/app.js`) using Leaflet.js + OpenStreetMap
- [x] Live device markers, device details inspector, settings editor, device registration modal, and auto-refresh

## 7. Phase 5 Acceptance Criteria (Location History)

- [x] `GET /api/devices/:id/history` with `date`/`from`/`to` filtering, `recorded_at` chronological ordering, and `limit`/`offset` pagination
- [x] Web Dashboard Location History view with device selector, date picker, Leaflet polyline route, interactive timeline, and pagination controls

## 8. Phase 6 & 7 Acceptance Criteria (Testing & Deployment)

- [x] Rate limiting (`backend/src/lib/rate_limit.ts`) and full PRD test suite (`docs/TEST_REPORT.md`)
- [x] Production Worker observability, remote D1 migration scripts, and deployment guide (`docs/DEPLOYMENT.md`)
