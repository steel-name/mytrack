import { errorResponse, jsonResponse, parseJsonBody } from "../lib/http";
import { authenticateActor, authenticateDevice, authenticateUser } from "../middleware/auth";
import type { Env } from "../types";

interface DeviceSettingsRow {
  id: string;
  device_id: string;
  tracking_enabled: number;
  update_interval: number;
  high_accuracy: number;
  history_retention_days: number;
  updated_at: string;
}

function toNullableFlag(value: unknown): number | null {
  if (value === undefined || value === null) return null;
  if (typeof value === "boolean") return value ? 1 : 0;
  if (value === 0 || value === 1) return value;
  return null;
}

export async function handleReportDeviceStatus(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateDevice(request, env);
  if (!auth.ok) return auth.response;

  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const { battery_level, is_charging, internet_connected, gps_enabled, recorded_at } = parsed.data;

  let normalizedBattery: number | null = null;
  if (battery_level !== undefined && battery_level !== null) {
    if (
      typeof battery_level !== "number" ||
      !Number.isInteger(battery_level) ||
      battery_level < 0 ||
      battery_level > 100
    ) {
      return errorResponse("battery_level must be an integer between 0 and 100", 400, "VALIDATION_ERROR");
    }
    normalizedBattery = battery_level;
  }

  if (typeof recorded_at !== "string" || Number.isNaN(Date.parse(recorded_at))) {
    return errorResponse("recorded_at must be a valid ISO-8601 timestamp", 400, "VALIDATION_ERROR");
  }

  const normalizedIsCharging = toNullableFlag(is_charging);
  const normalizedInternet = toNullableFlag(internet_connected);
  const normalizedGps = toNullableFlag(gps_enabled);
  const recordedAtIso = new Date(recorded_at).toISOString();
  const receivedAt = new Date().toISOString();
  const statusId = crypto.randomUUID();

  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO device_status (
         id, device_id, battery_level, is_charging, internet_connected, gps_enabled, recorded_at, received_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    ).bind(
      statusId,
      auth.device.id,
      normalizedBattery,
      normalizedIsCharging,
      normalizedInternet,
      normalizedGps,
      recordedAtIso,
      receivedAt,
    ),
    env.DB.prepare("UPDATE devices SET last_seen_at = ? WHERE id = ?").bind(receivedAt, auth.device.id),
  ]);

  return jsonResponse({
    status_id: statusId,
    received_at: receivedAt,
  });
}

export async function handleGetDeviceSettingsForDevice(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateDevice(request, env);
  if (!auth.ok) return auth.response;

  const row = await env.DB.prepare(
    `SELECT id, device_id, tracking_enabled, update_interval, high_accuracy, history_retention_days, updated_at
     FROM device_settings
     WHERE device_id = ?`,
  )
    .bind(auth.device.id)
    .first<DeviceSettingsRow>();

  if (!row) {
    return errorResponse("Device settings not found", 404, "SETTINGS_NOT_FOUND");
  }

  return jsonResponse({
    settings: {
      device_id: row.device_id,
      tracking_enabled: row.tracking_enabled === 1,
      update_interval: row.update_interval,
      high_accuracy: row.high_accuracy === 1,
      history_retention_days: row.history_retention_days,
      updated_at: row.updated_at,
    },
  });
}

export async function handleUpdateDeviceSettings(
  request: Request,
  env: Env,
  deviceId: string,
): Promise<Response> {
  const auth = await authenticateActor(request, env);
  if (!auth.ok) return auth.response;

  const owned = await env.DB.prepare("SELECT id FROM devices WHERE id = ? AND user_id = ?")
    .bind(deviceId, auth.userId)
    .first<{ id: string }>();

  if (!owned) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const current = await env.DB.prepare(
    `SELECT id, device_id, tracking_enabled, update_interval, high_accuracy, history_retention_days, updated_at
     FROM device_settings
     WHERE device_id = ?`,
  )
    .bind(deviceId)
    .first<DeviceSettingsRow>();

  if (!current) {
    return errorResponse("Device settings not found", 404, "SETTINGS_NOT_FOUND");
  }

  const { tracking_enabled, update_interval, high_accuracy, history_retention_days } = parsed.data;

  let nextTracking = current.tracking_enabled;
  if (tracking_enabled !== undefined) {
    if (typeof tracking_enabled !== "boolean") {
      return errorResponse("tracking_enabled must be a boolean", 400, "VALIDATION_ERROR");
    }
    nextTracking = tracking_enabled ? 1 : 0;
  }

  let nextInterval = current.update_interval;
  if (update_interval !== undefined) {
    if (
      typeof update_interval !== "number" ||
      !Number.isInteger(update_interval) ||
      update_interval < 5 ||
      update_interval > 3600
    ) {
      return errorResponse("update_interval must be an integer between 5 and 3600 seconds", 400, "VALIDATION_ERROR");
    }
    nextInterval = update_interval;
  }

  let nextHighAccuracy = current.high_accuracy;
  if (high_accuracy !== undefined) {
    if (typeof high_accuracy !== "boolean") {
      return errorResponse("high_accuracy must be a boolean", 400, "VALIDATION_ERROR");
    }
    nextHighAccuracy = high_accuracy ? 1 : 0;
  }

  let nextRetention = current.history_retention_days;
  if (history_retention_days !== undefined) {
    if (
      typeof history_retention_days !== "number" ||
      !Number.isInteger(history_retention_days) ||
      history_retention_days < 1 ||
      history_retention_days > 365
    ) {
      return errorResponse(
        "history_retention_days must be an integer between 1 and 365",
        400,
        "VALIDATION_ERROR",
      );
    }
    nextRetention = history_retention_days;
  }

  const updatedAt = new Date().toISOString();
  await env.DB.prepare(
    `UPDATE device_settings
     SET tracking_enabled = ?, update_interval = ?, high_accuracy = ?, history_retention_days = ?, updated_at = ?
     WHERE device_id = ?`,
  )
    .bind(nextTracking, nextInterval, nextHighAccuracy, nextRetention, updatedAt, deviceId)
    .run();

  return jsonResponse({
    settings: {
      device_id: deviceId,
      tracking_enabled: nextTracking === 1,
      update_interval: nextInterval,
      high_accuracy: nextHighAccuracy === 1,
      history_retention_days: nextRetention,
      updated_at: updatedAt,
    },
  });
}

export async function handleStartSession(request: Request, env: Env, deviceId: string): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const owned = await env.DB.prepare("SELECT id, status FROM devices WHERE id = ? AND user_id = ?")
    .bind(deviceId, auth.user.id)
    .first<{ id: string; status: string }>();

  if (!owned) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }
  if (owned.status !== "active") {
    return errorResponse("Cannot start session for non-active device", 400, "DEVICE_INACTIVE");
  }

  const sessionId = crypto.randomUUID();
  const startedAt = new Date().toISOString();

  await env.DB.prepare(
    `INSERT INTO tracking_sessions (id, device_id, started_by_user_id, status, started_at, ended_at)
     VALUES (?, ?, ?, 'active', ?, NULL)`,
  )
    .bind(sessionId, deviceId, auth.user.id, startedAt)
    .run();

  return jsonResponse(
    {
      session: {
        id: sessionId,
        device_id: deviceId,
        started_by_user_id: auth.user.id,
        status: "active",
        started_at: startedAt,
        ended_at: null,
      },
    },
    201,
  );
}

export async function handleStopSession(request: Request, env: Env, deviceId: string): Promise<Response> {
  const auth = await authenticateActor(request, env);
  if (!auth.ok) return auth.response;

  const owned = await env.DB.prepare("SELECT id FROM devices WHERE id = ? AND user_id = ?")
    .bind(deviceId, auth.userId)
    .first<{ id: string }>();

  if (!owned) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  const endedAt = new Date().toISOString();
  await env.DB.prepare(
    `UPDATE tracking_sessions
     SET status = 'ended', ended_at = ?
     WHERE device_id = ? AND status = 'active'`,
  )
    .bind(endedAt, deviceId)
    .run();

  return jsonResponse({ status: "ended", device_id: deviceId, ended_at: endedAt });
}
