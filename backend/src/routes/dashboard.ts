import { errorResponse, jsonResponse } from "../lib/http";
import { authenticateActor } from "../middleware/auth";
import type { Env } from "../types";

interface DeviceWithSettingsRow {
  id: string;
  user_id: string;
  device_uuid: string;
  device_name: string;
  manufacturer: string | null;
  platform: string;
  model: string | null;
  status: string;
  registered_at: string;
  last_seen_at: string | null;
  tracking_enabled: number | null;
  update_interval: number | null;
  high_accuracy: number | null;
  history_retention_days: number | null;
  settings_updated_at: string | null;
}

interface LatestLocationRow {
  latitude: number;
  longitude: number;
  accuracy: number | null;
  altitude: number | null;
  speed: number | null;
  heading: number | null;
  recorded_at: string;
  received_at: string;
}

interface LatestStatusRow {
  battery_level: number | null;
  is_charging: number | null;
  internet_connected: number | null;
  gps_enabled: number | null;
  recorded_at: string;
  received_at: string;
}

function isTimestampRecent(isoTimestamp: string | null, maxAgeSeconds: number, nowMs: number): boolean {
  if (!isoTimestamp) return false;
  const parsed = Date.parse(isoTimestamp);
  if (Number.isNaN(parsed)) return false;
  return nowMs - parsed <= maxAgeSeconds * 1000;
}

function toNullableBool(val: number | null): boolean | null {
  if (val === null || val === undefined) return null;
  return val === 1;
}

async function buildDeviceOverview(env: Env, row: DeviceWithSettingsRow, nowMs: number) {
  const [latestLocation, latestStatus] = await Promise.all([
    env.DB.prepare(
      `SELECT latitude, longitude, accuracy, altitude, speed, heading, recorded_at, received_at
       FROM location_points
       WHERE device_id = ?
       ORDER BY recorded_at DESC
       LIMIT 1`,
    )
      .bind(row.id)
      .first<LatestLocationRow>(),
    env.DB.prepare(
      `SELECT battery_level, is_charging, internet_connected, gps_enabled, recorded_at, received_at
       FROM device_status
       WHERE device_id = ?
       ORDER BY recorded_at DESC
       LIMIT 1`,
    )
      .bind(row.id)
      .first<LatestStatusRow>(),
  ]);

  const updateInterval = row.update_interval ?? 30;
  const staleThresholdSec = Math.max(updateInterval * 3, 180);
  const isOnline =
    row.status === "active" && isTimestampRecent(row.last_seen_at, staleThresholdSec, nowMs);

  return {
    id: row.id,
    device_uuid: row.device_uuid,
    device_name: row.device_name,
    manufacturer: row.manufacturer,
    platform: row.platform,
    model: row.model,
    status: row.status,
    is_online: isOnline,
    registered_at: row.registered_at,
    last_seen_at: row.last_seen_at,
    latest_location: latestLocation
      ? {
          ...latestLocation,
          is_stale: !isTimestampRecent(latestLocation.recorded_at, staleThresholdSec, nowMs),
        }
      : null,
    latest_status: latestStatus
      ? {
          battery_level: latestStatus.battery_level,
          is_charging: toNullableBool(latestStatus.is_charging),
          internet_connected: toNullableBool(latestStatus.internet_connected),
          gps_enabled: toNullableBool(latestStatus.gps_enabled),
          recorded_at: latestStatus.recorded_at,
          received_at: latestStatus.received_at,
          is_stale: !isTimestampRecent(latestStatus.recorded_at, staleThresholdSec, nowMs),
        }
      : null,
    settings: {
      tracking_enabled: (row.tracking_enabled ?? 1) === 1,
      update_interval: updateInterval,
      high_accuracy: (row.high_accuracy ?? 1) === 1,
      history_retention_days: row.history_retention_days ?? 30,
      updated_at: row.settings_updated_at,
    },
  };
}

export async function handleDashboardOverview(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateActor(request, env);
  if (!auth.ok) return auth.response;

  const result = await env.DB.prepare(
    `SELECT
       d.id, d.user_id, d.device_uuid, d.device_name, d.manufacturer, d.platform, d.model,
       d.status, d.registered_at, d.last_seen_at,
       s.tracking_enabled, s.update_interval, s.high_accuracy, s.history_retention_days,
       s.updated_at AS settings_updated_at
     FROM devices d
     LEFT JOIN device_settings s ON s.device_id = d.id
     WHERE d.user_id = ?
     ORDER BY d.registered_at DESC`,
  )
    .bind(auth.userId)
    .all<DeviceWithSettingsRow>();

  const nowMs = Date.now();
  const rows = result.results ?? [];
  const devices = await Promise.all(rows.map((row) => buildDeviceOverview(env, row, nowMs)));

  const onlineDevices = devices.filter((d) => d.is_online).length;
  const revokedDevices = devices.filter((d) => d.status === "revoked").length;

  return jsonResponse({
    summary: {
      total_devices: devices.length,
      online_devices: onlineDevices,
      offline_devices: devices.length - onlineDevices,
      revoked_devices: revokedDevices,
    },
    devices,
    generated_at: new Date(nowMs).toISOString(),
  });
}

export async function handleDeviceOverview(
  request: Request,
  env: Env,
  deviceId: string,
): Promise<Response> {
  const auth = await authenticateActor(request, env);
  if (!auth.ok) return auth.response;

  const row = await env.DB.prepare(
    `SELECT
       d.id, d.user_id, d.device_uuid, d.device_name, d.manufacturer, d.platform, d.model,
       d.status, d.registered_at, d.last_seen_at,
       s.tracking_enabled, s.update_interval, s.high_accuracy, s.history_retention_days,
       s.updated_at AS settings_updated_at
     FROM devices d
     LEFT JOIN device_settings s ON s.device_id = d.id
     WHERE d.id = ? AND d.user_id = ?`,
  )
    .bind(deviceId, auth.userId)
    .first<DeviceWithSettingsRow>();

  if (!row) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  const device = await buildDeviceOverview(env, row, Date.now());
  return jsonResponse({ device });
}
