import { hashToken } from "../lib/crypto";
import { errorResponse, extractBearerToken } from "../lib/http";
import type { AuthenticatedDevice, AuthenticatedUser, Env } from "../types";

interface UserSessionRow {
  session_id: string;
  user_id: string;
  name: string;
  email: string;
  expires_at: string;
  revoked_at: string | null;
}

interface DeviceCredentialRow {
  credential_id: string;
  device_id: string;
  user_id: string;
  device_uuid: string;
  device_name: string;
  status: string;
  expires_at: string | null;
  revoked_at: string | null;
}

export async function authenticateUser(
  request: Request,
  env: Env,
): Promise<{ ok: true; user: AuthenticatedUser } | { ok: false; response: Response }> {
  const token = extractBearerToken(request);
  if (!token) {
    return { ok: false, response: errorResponse("Missing authorization token", 401, "UNAUTHORIZED") };
  }

  const tokenHash = await hashToken(token);
  const row = await env.DB.prepare(
    `SELECT
       s.id AS session_id,
       s.user_id AS user_id,
       u.name AS name,
       u.email AS email,
       s.expires_at AS expires_at,
       s.revoked_at AS revoked_at
     FROM user_sessions s
     INNER JOIN users u ON u.id = s.user_id
     WHERE s.token_hash = ?`,
  )
    .bind(tokenHash)
    .first<UserSessionRow>();

  if (!row || row.revoked_at !== null) {
    return { ok: false, response: errorResponse("Invalid or revoked token", 401, "UNAUTHORIZED") };
  }

  if (Date.parse(row.expires_at) <= Date.now()) {
    return { ok: false, response: errorResponse("Session expired", 401, "TOKEN_EXPIRED") };
  }

  return {
    ok: true,
    user: {
      id: row.user_id,
      name: row.name,
      email: row.email,
      sessionId: row.session_id,
    },
  };
}

export async function authenticateDevice(
  request: Request,
  env: Env,
): Promise<{ ok: true; device: AuthenticatedDevice } | { ok: false; response: Response }> {
  const token = extractBearerToken(request);
  if (!token) {
    return { ok: false, response: errorResponse("Missing device token", 401, "UNAUTHORIZED") };
  }

  const tokenHash = await hashToken(token);
  const row = await env.DB.prepare(
    `SELECT
       c.id AS credential_id,
       c.device_id AS device_id,
       d.user_id AS user_id,
       d.device_uuid AS device_uuid,
       d.device_name AS device_name,
       d.status AS status,
       c.expires_at AS expires_at,
       c.revoked_at AS revoked_at
     FROM device_credentials c
     INNER JOIN devices d ON d.id = c.device_id
     WHERE c.token_hash = ?`,
  )
    .bind(tokenHash)
    .first<DeviceCredentialRow>();

  if (!row || row.revoked_at !== null || row.status !== "active") {
    return { ok: false, response: errorResponse("Invalid or revoked device token", 401, "DEVICE_UNAUTHORIZED") };
  }

  if (row.expires_at && Date.parse(row.expires_at) <= Date.now()) {
    return { ok: false, response: errorResponse("Device token expired", 401, "DEVICE_TOKEN_EXPIRED") };
  }

  return {
    ok: true,
    device: {
      id: row.device_id,
      userId: row.user_id,
      deviceUuid: row.device_uuid,
      deviceName: row.device_name,
      status: row.status,
      credentialId: row.credential_id,
    },
  };
}

export async function authenticateActor(
  request: Request,
  env: Env,
): Promise<{ ok: true; userId: string; deviceId?: string } | { ok: false; response: Response }> {
  const token = extractBearerToken(request);
  if (!token) {
    return { ok: false, response: errorResponse("Missing authorization token", 401, "UNAUTHORIZED") };
  }

  if (token.startsWith("myt_dev_")) {
    const devAuth = await authenticateDevice(request, env);
    if (!devAuth.ok) return devAuth;
    return { ok: true, userId: devAuth.device.userId, deviceId: devAuth.device.id };
  }

  const usrAuth = await authenticateUser(request, env);
  if (!usrAuth.ok) return usrAuth;
  return { ok: true, userId: usrAuth.user.id };
}
