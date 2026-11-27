# MYTRACK

Multi-device Android location tracking system with Cloudflare Workers, Cloudflare D1, and Web Dashboard.

## Repository Structure

- `backend/` — Cloudflare Workers REST API & D1 database migrations
- `web/` — Web Dashboard (Cloudflare Pages + Leaflet.js) *(Phase 4)*
- `mobile/` — Android Tracker application *(Phase 3)*
- `docs/` — Architecture & API documentation

## Phase 1: Foundation

- Repository & modular folder structure
- Cloudflare Workers TypeScript setup (`backend/`)
- Cloudflare D1 SQLite schema & migration (`backend/migrations/0001_initial_schema.sql`)
- Health check endpoint (`GET /api/health`)

### Local Verification

```bash
cd backend
npm install
npm run db:migrate:local
npm test
npm run dev
```
