import { errorResponse, jsonResponse } from "../lib/http";
import { authenticateActor } from "../middleware/auth";
import type { Env } from "../types";

interface HistoryPointRow {
  id: string;
  device_id: string;
  session_id: string | null;
  latitude: number;
  longitude: number;
  accuracy: number | null;
  altitude: number | null;
  speed: number | null;
  heading: number | null;
  recorded_at: string;
  received_at: string;
}

const DEFAULT_LIMIT = 100;
const MAX_LIMIT = 500;

export async function handleDeviceHistory(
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

  const url = new URL(request.url);
  const dateParam = url.searchParams.get("date");
  const fromParam = url.searchParams.get("from");
  const toParam = url.searchParams.get("to");
  const orderParam = url.searchParams.get("order")?.toLowerCase() === "desc" ? "DESC" : "ASC";

  const rawLimit = Number(url.searchParams.get("limit") ?? DEFAULT_LIMIT);
  const rawOffset = Number(url.searchParams.get("offset") ?? 0);
  const limit = Number.isInteger(rawLimit) && rawLimit >= 1 ? Math.min(rawLimit, MAX_LIMIT) : DEFAULT_LIMIT;
  const offset = Number.isInteger(rawOffset) && rawOffset >= 0 ? rawOffset : 0;

  const conditions: string[] = ["device_id = ?"];
  const params: unknown[] = [deviceId];

  if (dateParam) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(dateParam)) {
      return errorResponse("date must be in YYYY-MM-DD format", 400, "VALIDATION_ERROR");
    }
    const start = new Date(`${dateParam}T00:00:00.000Z`);
    if (Number.isNaN(start.getTime())) {
      return errorResponse("Invalid date value", 400, "VALIDATION_ERROR");
    }
    const end = new Date(start.getTime() + 24 * 60 * 60 * 1000);
    conditions.push("recorded_at >= ? AND recorded_at < ?");
    params.push(start.toISOString(), end.toISOString());
  } else {
    if (fromParam) {
      if (Number.isNaN(Date.parse(fromParam))) {
        return errorResponse("from must be a valid ISO-8601 timestamp", 400, "VALIDATION_ERROR");
      }
      conditions.push("recorded_at >= ?");
      params.push(new Date(fromParam).toISOString());
    }
    if (toParam) {
      if (Number.isNaN(Date.parse(toParam))) {
        return errorResponse("to must be a valid ISO-8601 timestamp", 400, "VALIDATION_ERROR");
      }
      conditions.push("recorded_at <= ?");
      params.push(new Date(toParam).toISOString());
    }
  }

  const whereClause = conditions.join(" AND ");

  const countRow = await env.DB.prepare(
    `SELECT COUNT(*) AS total FROM location_points WHERE ${whereClause}`,
  )
    .bind(...params)
    .first<{ total: number }>();

  const total = countRow?.total ?? 0;

  const rowsResult = await env.DB.prepare(
    `SELECT id, device_id, session_id, latitude, longitude, accuracy, altitude, speed, heading, recorded_at, received_at
     FROM location_points
     WHERE ${whereClause}
     ORDER BY recorded_at ${orderParam}
     LIMIT ? OFFSET ?`,
  )
    .bind(...params, limit, offset)
    .all<HistoryPointRow>();

  const points = rowsResult.results ?? [];

  return jsonResponse({
    device_id: deviceId,
    points,
    pagination: {
      total,
      limit,
      offset,
      has_more: offset + points.length < total,
    },
  });
}
