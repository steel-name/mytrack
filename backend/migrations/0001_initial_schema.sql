-- MYTRACK v1.0 Initial Database Schema (Cloudflare D1 / SQLite)
-- Follows ERD MYTRACK v1.0 with foreign keys, unique constraints, and indexes.

PRAGMA foreign_keys = ON;

-- 1. USERS
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- 2. DEVICES
CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  device_uuid TEXT NOT NULL UNIQUE,
  device_name TEXT NOT NULL,
  manufacturer TEXT,
  platform TEXT NOT NULL,
  model TEXT,
  status TEXT NOT NULL DEFAULT 'active',
  registered_at TEXT NOT NULL,
  last_seen_at TEXT,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_devices_user_id ON devices(user_id);
CREATE INDEX IF NOT EXISTS idx_devices_status ON devices(status);

-- 3. DEVICE_CREDENTIALS
CREATE TABLE IF NOT EXISTS device_credentials (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL,
  expires_at TEXT,
  revoked_at TEXT,
  FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_device_credentials_device_id ON device_credentials(device_id);

-- 4. TRACKING_SESSIONS
CREATE TABLE IF NOT EXISTS tracking_sessions (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  started_by_user_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  started_at TEXT NOT NULL,
  ended_at TEXT,
  FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE,
  FOREIGN KEY (started_by_user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_tracking_sessions_device_id ON tracking_sessions(device_id);
CREATE INDEX IF NOT EXISTS idx_tracking_sessions_status ON tracking_sessions(status);

-- 5. LOCATION_POINTS
CREATE TABLE IF NOT EXISTS location_points (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  session_id TEXT,
  idempotency_key TEXT NOT NULL,
  latitude REAL NOT NULL,
  longitude REAL NOT NULL,
  accuracy REAL,
  altitude REAL,
  speed REAL,
  heading REAL,
  recorded_at TEXT NOT NULL,
  received_at TEXT NOT NULL,
  FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE,
  FOREIGN KEY (session_id) REFERENCES tracking_sessions(id) ON DELETE SET NULL,
  UNIQUE (device_id, idempotency_key)
);

CREATE INDEX IF NOT EXISTS idx_location_points_device_recorded
  ON location_points(device_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_location_points_session_id
  ON location_points(session_id);

-- 6. DEVICE_STATUS
CREATE TABLE IF NOT EXISTS device_status (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  battery_level INTEGER,
  is_charging INTEGER,
  internet_connected INTEGER,
  gps_enabled INTEGER,
  recorded_at TEXT NOT NULL,
  received_at TEXT NOT NULL,
  FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_device_status_device_recorded
  ON device_status(device_id, recorded_at DESC);

-- 7. DEVICE_SETTINGS
CREATE TABLE IF NOT EXISTS device_settings (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL UNIQUE,
  tracking_enabled INTEGER NOT NULL DEFAULT 1,
  update_interval INTEGER NOT NULL DEFAULT 30,
  high_accuracy INTEGER NOT NULL DEFAULT 1,
  history_retention_days INTEGER NOT NULL DEFAULT 30,
  updated_at TEXT NOT NULL,
  FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE
);
