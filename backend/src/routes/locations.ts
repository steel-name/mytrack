import { errorResponse, isNonEmptyString, jsonResponse, parseJsonBody } from "../lib/http";
import { authenticateDevice } from "../middleware/auth";
import type { Env } from "../types";

const MAX_BATCH_SIZE = 100;

interface RawLocationPoint {
  idempotency_key?: unknown;
  latitude?: unknown;
  longitude?: unknown;
  accuracy?: unknown;
  altitude?: unknown;
  speed?: unknown;
  heading?: unknown;
  recorded_at?: unknown;
  session_id?: unknown;
}

interface ValidatedLocationPoint {
  idempotencyKey: string;
  latitude: number;
  longitude: number;
  accuracy: number | null;
  altitude: number | null;
  speed: number | null;
  heading: number | null;
  recordedAt: string;
  sessionId: string | null;
}

function isFiniteNumber(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function isValidIsoTimestamp(value: unknown): value is string {
  if (typeof value !== "string" || value.trim().length === 0) return false;
  return !Number.isNaN(Date.parse(value));
}

function validatePoint(raw: RawLocationPoint, index: number): { ok: true; point: ValidatedLocationPoint } | { ok: false; error: string } {
  if (!isNonEmptyString(raw.idempotency_key, 128)) {
    return { ok: false, error: `points[${index}].idempotency_key is required` };
  }
  if (!isFiniteNumber(raw.latitude) || raw.latitude < -90 || raw.latitude > 90) {
    return { ok: false, error: `points[${index}].latitude must be between -90 and 90` };
  }
  if (!isFiniteNumber(raw.longitude) || raw.longitude < -180 || raw.longitude > 180) {
    return { ok: false, error: `points[${index}].longitude must be between -180 and 180` };
  }
  if (raw.accuracy !== undefined && raw.accuracy !== null && (!isFiniteNumber(raw.accuracy) || raw.accuracy < 0)) {
    return { ok: false, error: `points[${index}].accuracy must be >= 0` };
  }
  if (raw.altitude !== undefined && raw.altitude !== null && !isFiniteNumber(raw.altitude)) {
    return { ok: false, error: `points[${index}].altitude must be a finite number` };
  }
  if (raw.speed !== undefined && raw.speed !== null && (!isFiniteNumber(raw.speed) || raw.speed < 0)) {
    return { ok: false, error: `points[${index}].speed must be >= 0` };
  }
  if (
    raw.heading !== undefined &&
    raw.heading !== null &&
    (!isFiniteNumber(raw.heading) || raw.heading < 0 || raw.heading > 360)
  ) {
    return { ok: false, error: `points[${index}].heading must be between 0 and 360` };
  }
  if (!isValidIsoTimestamp(raw.recorded_at)) {
    return { ok: false, error: `points[${index}].recorded_at must be a valid ISO-8601 timestamp` };
  }
  if (raw.session_id !== undefined && raw.session_id !== null && !isNonEmptyString(raw.session_id, 128)) {
    return { ok: false, error: `points[${index}].session_id must be a non-empty string` };
  }

  return {
    ok: true,
    point: {
      idempotencyKey: raw.idempotency_key.trim(),
      latitude: raw.latitude,
      longitude: raw.longitude,
      accuracy: raw.accuracy == null ? null : (raw.accuracy as number),
      altitude: raw.altitude == null ? null : (raw.altitude as number),
      speed: raw.speed == null ? null : (raw.speed as number),
      heading: raw.heading == null ? null : (raw.heading as number),
      recordedAt: new Date(raw.recorded_at).toISOString(),
      sessionId: raw.session_id == null ? null : (raw.session_id as string).trim(),
    },
  };
}

export async function handleIngestLocations(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateDevice(request, env);
  if (!auth.ok) return auth.response;

  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const rawList: RawLocationPoint[] = Array.isArray(parsed.data.points)
    ? (parsed.data.points as RawLocationPoint[])
    : [parsed.data as RawLocationPoint];

  if (rawList.length === 0) {
    return errorResponse("At least one location point is required", 400, "VALIDATION_ERROR");
  }
  if (rawList.length > MAX_BATCH_SIZE) {
    return errorResponse(`Batch size cannot exceed ${MAX_BATCH_SIZE} points`, 400, "BATCH_TOO_LARGE");
  }

  const validated: ValidatedLocationPoint[] = [];
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i];
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      return errorResponse(`points[${i}] must be an object`, 400, "VALIDATION_ERROR");
    }
    const check = validatePoint(item, i);
    if (!check.ok) {
      return errorResponse(check.error, 400, "VALIDATION_ERROR");
    }
    validated.push(check.point);
  }

  // Verify any referenced session_id belongs to this device
  const sessionIds = [...new Set(validated.map((p) => p.sessionId).filter((s): s is string => s !== null))];
  for (const sessionId of sessionIds) {
    const sessionRow = await env.DB.prepare("SELECT id FROM tracking_sessions WHERE id = ? AND device_id = ?")
      .bind(sessionId, auth.device.id)
      .first<{ id: string }>();
    if (!sessionRow) {
      return errorResponse(`Invalid session_id: ${sessionId}`, 400, "INVALID_SESSION");
    }
  }

  const receivedAt = new Date().toISOString();
  let accepted = 0;
  let duplicates = 0;

  for (const point of validated) {
    const existing = await env.DB.prepare(
      "SELECT id FROM location_points WHERE device_id = ? AND idempotency_key = ?",
    )
      .bind(auth.device.id, point.idempotencyKey)
      .first<{ id: string }>();

    if (existing) {
      duplicates++;
      continue;
    }

    await env.DB.prepare(
      `INSERT INTO location_points (
         id, device_id, session_id, idempotency_key,
         latitude, longitude, accuracy, altitude, speed, heading,
         recorded_at, received_at
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(
        crypto.randomUUID(),
        auth.device.id,
        point.sessionId,
        point.idempotencyKey,
        point.latitude,
        point.longitude,
        point.accuracy,
        point.altitude,
        point.speed,
        point.heading,
        point.recordedAt,
        receivedAt,
      )
      .run();

    accepted++;
  }

  await env.DB.prepare("UPDATE devices SET last_seen_at = ? WHERE id = ?")
    .bind(receivedAt, auth.device.id)
    .run();

  return jsonResponse({
    accepted,
    duplicates,
    total: validated.length,
    received_at: receivedAt,
  });
}
