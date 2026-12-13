import { generateToken, hashToken } from "../lib/crypto";
import { errorResponse, isNonEmptyString, jsonResponse, parseJsonBody } from "../lib/http";
import { authenticateDevice, authenticateUser } from "../middleware/auth";
import type { Env } from "../types";

interface DeviceRow {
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
}

export async function handleRegisterDevice(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  return enrollDeviceForUserId(request, env, auth.user.id);
}

export async function handleEnrollDevice(request: Request, env: Env): Promise<Response> {
  let owner: { id: string } | null = null;
  if (env.OWNER_EMAIL && env.OWNER_EMAIL.trim().length > 0) {
    owner = await env.DB.prepare("SELECT id FROM users WHERE email = ?")
      .bind(env.OWNER_EMAIL.trim().toLowerCase())
      .first<{ id: string }>();
  } else {
    owner = await env.DB.prepare("SELECT id FROM users ORDER BY created_at ASC LIMIT 1").first<{ id: string }>();
  }

  if (!owner) {
    return errorResponse(
      "No owner account provisioned yet. Add a user first.",
      404,
      "OWNER_NOT_FOUND",
    );
  }

  return enrollDeviceForUserId(request, env, owner.id);
}

async function enrollDeviceForUserId(request: Request, env: Env, userId: string): Promise<Response> {

  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const { device_uuid, device_name, manufacturer, platform, model } = parsed.data;

  if (!isNonEmptyString(device_uuid, 128)) {
    return errorResponse("device_uuid is required", 400, "VALIDATION_ERROR");
  }
  if (!isNonEmptyString(device_name, 100)) {
    return errorResponse("device_name is required", 400, "VALIDATION_ERROR");
  }

  const normalizedPlatform =
    typeof platform === "string" && platform.trim().length > 0 ? platform.trim().toLowerCase() : "android";
  if (normalizedPlatform !== "android") {
    return errorResponse("Only android platform is supported in v1.0", 400, "VALIDATION_ERROR");
  }

  const existing = await env.DB.prepare("SELECT id FROM devices WHERE device_uuid = ?")
    .bind(device_uuid.trim())
    .first<{ id: string }>();

  if (existing) {
    return errorResponse("Device UUID is already registered", 409, "DEVICE_EXISTS");
  }

  const deviceId = crypto.randomUUID();
  const credentialId = crypto.randomUUID();
  const settingsId = crypto.randomUUID();
  const now = new Date().toISOString();
  const deviceToken = generateToken("myt_dev_");
  const tokenHash = await hashToken(deviceToken);

  const cleanManufacturer = typeof manufacturer === "string" && manufacturer.trim() ? manufacturer.trim() : null;
  const cleanModel = typeof model === "string" && model.trim() ? model.trim() : null;

  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO devices (id, user_id, device_uuid, device_name, manufacturer, platform, model, status, registered_at, last_seen_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, 'active', ?, NULL)`,
    ).bind(
      deviceId,
      userId,
      device_uuid.trim(),
      device_name.trim(),
      cleanManufacturer,
      normalizedPlatform,
      cleanModel,
      now,
    ),
    env.DB.prepare(
      `INSERT INTO device_credentials (id, device_id, token_hash, created_at, expires_at, revoked_at)
       VALUES (?, ?, ?, ?, NULL, NULL)`,
    ).bind(credentialId, deviceId, tokenHash, now),
    env.DB.prepare(
      `INSERT INTO device_settings (id, device_id, tracking_enabled, update_interval, high_accuracy, history_retention_days, updated_at)
       VALUES (?, ?, 1, 30, 1, 30, ?)`,
    ).bind(settingsId, deviceId, now),
  ]);

  return jsonResponse(
    {
      device: {
        id: deviceId,
        user_id: userId,
        device_uuid: device_uuid.trim(),
        device_name: device_name.trim(),
        manufacturer: cleanManufacturer,
        platform: normalizedPlatform,
        model: cleanModel,
        status: "active",
        registered_at: now,
        last_seen_at: null,
      },
      device_token: deviceToken,
    },
    201,
  );
}

export async function handleListDevices(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const result = await env.DB.prepare(
    `SELECT id, user_id, device_uuid, device_name, manufacturer, platform, model, status, registered_at, last_seen_at
     FROM devices
     WHERE user_id = ?
     ORDER BY registered_at DESC`,
  )
    .bind(auth.user.id)
    .all<DeviceRow>();

  return jsonResponse({ devices: result.results ?? [] });
}

export async function handleGetDevice(request: Request, env: Env, deviceId: string): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const device = await env.DB.prepare(
    `SELECT id, user_id, device_uuid, device_name, manufacturer, platform, model, status, registered_at, last_seen_at
     FROM devices
     WHERE id = ? AND user_id = ?`,
  )
    .bind(deviceId, auth.user.id)
    .first<DeviceRow>();

  if (!device) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  return jsonResponse({ device });
}

export async function handleRevokeDevice(request: Request, env: Env, deviceId: string): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const device = await env.DB.prepare("SELECT id FROM devices WHERE id = ? AND user_id = ?")
    .bind(deviceId, auth.user.id)
    .first<{ id: string }>();

  if (!device) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("UPDATE device_credentials SET revoked_at = ? WHERE device_id = ? AND revoked_at IS NULL").bind(
      now,
      deviceId,
    ),
    env.DB.prepare("UPDATE devices SET status = 'revoked' WHERE id = ? AND user_id = ?").bind(deviceId, auth.user.id),
  ]);

  return jsonResponse({ status: "revoked", device_id: deviceId });
}

export async function handleDeleteDevice(request: Request, env: Env, deviceId: string): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const device = await env.DB.prepare("SELECT id FROM devices WHERE id = ? AND user_id = ?")
    .bind(deviceId, auth.user.id)
    .first<{ id: string }>();

  if (!device) {
    return errorResponse("Device not found", 404, "DEVICE_NOT_FOUND");
  }

  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("UPDATE device_credentials SET revoked_at = ? WHERE device_id = ? AND revoked_at IS NULL").bind(
      now,
      deviceId,
    ),
    env.DB.prepare("DELETE FROM devices WHERE id = ? AND user_id = ?").bind(deviceId, auth.user.id),
  ]);

  return jsonResponse({ status: "deleted", device_id: deviceId });
}

export async function handleDeviceMe(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateDevice(request, env);
  if (!auth.ok) return auth.response;

  return jsonResponse({ device: auth.device });
}
