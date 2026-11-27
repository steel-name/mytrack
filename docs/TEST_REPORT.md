# MYTRACK v1.0 Test Report (Phase 6)

**Test Run:** `npm run typecheck && npm test` in `backend/`  
**Result:** 6 test files passed, **14/14 tests passed** (0 failures).

## PRD Section 10 Test Scenarios

| # | Scenario | Result | Verification Source |
|---|----------|--------|---------------------|
| 1 | Registrasi akun berhasil | **PASS** | `backend/test/auth_devices.test.ts` |
| 2 | Login dengan kredensial valid | **PASS** | `backend/test/auth_devices.test.ts` |
| 3 | Login dengan kredensial salah | **PASS** | `backend/test/auth_devices.test.ts` |
| 4 | Registrasi perangkat baru | **PASS** | `backend/test/auth_devices.test.ts` |
| 5 | Mengirim koordinat GPS | **PASS** | `backend/test/tracking_engine.test.ts` |
| 6 | Menampilkan lokasi di dashboard | **PASS** | `backend/test/dashboard.test.ts` (`/api/dashboard/overview`) + `web/app.js` |
| 7 | Menjalankan tracking ketika layar terkunci | **PENDING DEVICE** | Foreground service & permissions configured in `mobile/android/app/src/main/AndroidManifest.xml`; requires physical Android/emulator run (`flutter`/`adb` not installed in environment) |
| 8 | Menjalankan tracking ketika internet mati | **PENDING DEVICE** | SQLite offline queue implemented in `mobile/lib/storage/offline_queue_db.dart`; requires physical Android/emulator run |
| 9 | Sinkronisasi setelah internet kembali | **PASS** | `backend/test/tracking_engine.test.ts` & `backend/test/history.test.ts` (batch ingestion + chronological `recorded_at` order) |
| 10 | Mencegah duplikasi koordinat | **PASS** | `backend/test/tracking_engine.test.ts` (`idempotency_key` deduplication) |
| 11 | Menghapus perangkat | **PASS** | `backend/test/auth_devices.test.ts` |
| 12 | Memastikan perangkat yang dicabut tidak dapat mengirim data | **PASS** | `backend/test/auth_devices.test.ts` & `backend/test/tracking_engine.test.ts` |
| 13 | Memastikan pengguna tidak bisa membaca data pengguna lain | **PASS** | `backend/test/auth_devices.test.ts` & `backend/test/history.test.ts` |

## Additional Phase 6 Checks

- **Multi-device tracking:** **PASS** (`backend/test/prd_scenarios.test.ts`)
- **Security (invalid coordinates + auth rate limiting 429):** **PASS** (`backend/test/prd_scenarios.test.ts`)
- **Web Dashboard JS syntax:** **PASS** (`node --check web/api.js` & `node --check web/app.js`)
