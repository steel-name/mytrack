import { describe, expect, it } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/types";
import { createTestD1 } from "./helpers/d1-sqlite";

async function jsonRequest(
  env: Env,
  path: string,
  method: string,
  body?: unknown,
  token?: string,
): Promise<{ status: number; data: Record<string, any> }> {
  const headers: Record<string, string> = {};
  if (body !== undefined) {
    headers["Content-Type"] = "application/json";
  }
  if (token) {
    headers["Authorization"] = `Bearer ${token}`;
  }
  const req = new Request(`https://example.com${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const res = await worker.fetch(req, env);
  const data = (await res.json()) as Record<string, any>;
  return { status: res.status, data };
}

async function setupUserAndDevice() {
  const env: Env = { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };
  const userRes = await jsonRequest(env, "/api/auth/register", "POST", {
    name: "Owner",
    email: "owner@example.com",
    password: "Password123!",
  });
  const userToken = userRes.data.token as string;

  const devRes = await jsonRequest(
    env,
    "/api/devices",
    "POST",
    {
      device_uuid: "android-uuid-123",
      device_name: "Work Phone",
      manufacturer: "Samsung",
      platform: "android",
      model: "Galaxy S24",
    },
    userToken,
  );
  const deviceId = devRes.data.device.id as string;
  const deviceToken = devRes.data.device_token as string;
  return { env, userToken, deviceId, deviceToken };
}

describe("Phase 3: Tracking Engine", () => {
  it("Test 5, 9, 10: ingests GPS points, supports offline batch sync, prevents duplicates via idempotency_key", async () => {
    const { env, userToken, deviceId, deviceToken } = await setupUserAndDevice();

    // Start a tracking session
    const sessionRes = await jsonRequest(
      env,
      `/api/devices/${deviceId}/sessions/start`,
      "POST",
      undefined,
      userToken,
    );
    expect(sessionRes.status).toBe(201);
    const sessionId = sessionRes.data.session.id as string;

    // Single point ingestion
    const single = await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        idempotency_key: "pt-001",
        latitude: -6.2088,
        longitude: 106.8456,
        accuracy: 8.5,
        altitude: 15,
        speed: 1.2,
        heading: 90,
        recorded_at: "2026-11-27T04:00:00.000Z",
        session_id: sessionId,
      },
      deviceToken,
    );
    expect(single.status).toBe(200);
    expect(single.data.accepted).toBe(1);
    expect(single.data.duplicates).toBe(0);

    // Offline batch sync with 1 duplicate (pt-001) and 2 new points
    const batch = await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        points: [
          {
            idempotency_key: "pt-001",
            latitude: -6.2088,
            longitude: 106.8456,
            recorded_at: "2026-11-27T04:00:00.000Z",
          },
          {
            idempotency_key: "pt-002",
            latitude: -6.209,
            longitude: 106.846,
            recorded_at: "2026-11-27T04:00:30.000Z",
          },
          {
            idempotency_key: "pt-003",
            latitude: -6.2095,
            longitude: 106.8465,
            recorded_at: "2026-11-27T04:01:00.000Z",
          },
        ],
      },
      deviceToken,
    );
    expect(batch.status).toBe(200);
    expect(batch.data.accepted).toBe(2);
    expect(batch.data.duplicates).toBe(1);
    expect(batch.data.total).toBe(3);

    const countRow = await env.DB.prepare("SELECT COUNT(*) AS cnt FROM location_points WHERE device_id = ?")
      .bind(deviceId)
      .first<{ cnt: number }>();
    expect(countRow?.cnt).toBe(3);

    // Stop session
    const stopRes = await jsonRequest(
      env,
      `/api/devices/${deviceId}/sessions/stop`,
      "POST",
      undefined,
      userToken,
    );
    expect(stopRes.status).toBe(200);
    expect(stopRes.data.status).toBe("ended");
  });

  it("Test 12: rejects location ingestion from a revoked device", async () => {
    const { env, userToken, deviceId, deviceToken } = await setupUserAndDevice();

    await jsonRequest(env, `/api/devices/${deviceId}/revoke`, "POST", undefined, userToken);

    const res = await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        idempotency_key: "pt-revoked",
        latitude: -6.2,
        longitude: 106.8,
        recorded_at: "2026-11-27T04:00:00.000Z",
      },
      deviceToken,
    );
    expect(res.status).toBe(401);
  });

  it("FR-05 & FR-08: reports device status (preserving unknown/null) and syncs device settings", async () => {
    const { env, userToken, deviceId, deviceToken } = await setupUserAndDevice();

    // Report status with unknown gps_enabled (null)
    const statusRes = await jsonRequest(
      env,
      "/api/device/status",
      "POST",
      {
        battery_level: 78,
        is_charging: false,
        internet_connected: true,
        gps_enabled: null,
        recorded_at: "2026-11-27T04:05:00.000Z",
      },
      deviceToken,
    );
    expect(statusRes.status).toBe(200);
    expect(statusRes.data.status_id).toBeTruthy();

    const storedStatus = await env.DB.prepare(
      "SELECT battery_level, is_charging, internet_connected, gps_enabled FROM device_status WHERE id = ?",
    )
      .bind(statusRes.data.status_id)
      .first<{ battery_level: number; is_charging: number; internet_connected: number; gps_enabled: number | null }>();
    expect(storedStatus?.battery_level).toBe(78);
    expect(storedStatus?.is_charging).toBe(0);
    expect(storedStatus?.internet_connected).toBe(1);
    expect(storedStatus?.gps_enabled).toBeNull();

    // Owner updates settings
    const updateRes = await jsonRequest(
      env,
      `/api/devices/${deviceId}/settings`,
      "PUT",
      {
        tracking_enabled: true,
        update_interval: 60,
        high_accuracy: false,
        history_retention_days: 90,
      },
      userToken,
    );
    expect(updateRes.status).toBe(200);
    expect(updateRes.data.settings.update_interval).toBe(60);

    // Device fetches updated settings
    const devSettings = await jsonRequest(env, "/api/device/settings", "GET", undefined, deviceToken);
    expect(devSettings.status).toBe(200);
    expect(devSettings.data.settings.update_interval).toBe(60);
    expect(devSettings.data.settings.high_accuracy).toBe(false);
    expect(devSettings.data.settings.history_retention_days).toBe(90);
  });
});
