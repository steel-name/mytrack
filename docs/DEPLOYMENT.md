# MYTRACK v1.0 Deployment Guide (Phase 7)

## 1. Prerequisites

- Cloudflare account authenticated with Wrangler (`npx wrangler login`)
- Node.js 22+
- Flutter SDK + Android SDK (for building the Android APK in `mobile/`)

## 2. Database Deployment (Cloudflare D1)

1. Create the production D1 database:
   ```bash
   cd backend
   npx wrangler d1 create mytrack-db
   ```
2. Copy the returned `database_id` into `backend/wrangler.toml`.
3. Apply migrations to production D1:
   ```bash
   npm run db:migrate:remote
   ```

## 3. Backend Deployment (Cloudflare Workers)

```bash
cd backend
npm run typecheck
npm test
npm run deploy
```

Verify the deployed health check endpoint:
```bash
curl https://<your-worker-subdomain>.workers.dev/api/health
```
Expected response: HTTP `200` with `"status": "ok"` and `"database": "connected"`.

## 4. Web Dashboard Deployment (Cloudflare Pages)

```bash
npx wrangler pages deploy web --project-name mytrack-web
```

When opening the deployed dashboard, enter your production Worker URL (`https://<your-worker-subdomain>.workers.dev`) in the **API Base URL** field on the Sign In screen.

## 5. Android Tracker Build (`mobile/`)

```bash
cd mobile
flutter pub get
flutter test
flutter build apk --release
```

Install on an Android device via `adb install build/app/outputs/flutter-apk/app-release.apk`, register the device in the Web Dashboard, and paste the one-time `myt_dev_...` token into the app.

## 6. Monitoring

- **Health Check:** Poll `GET /api/health` (verifies Worker + D1 connectivity).
- **Live Logs:** `cd backend && npx wrangler tail`
- **Workers Observability:** Enabled in `backend/wrangler.toml` (`[observability] enabled = true`).
