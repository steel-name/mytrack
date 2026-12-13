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
  if (body !== undefined) headers["Content-Type"] = "application/json";
  if (token) headers["Authorization"] = `Bearer ${token}`;

  const req = new Request(`https://example.com${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const res = await worker.fetch(req, env);
  const data = (await res.json()) as Record<string, any>;
  return { status: res.status, data };
}

describe("Phase 4: Dashboard Overview & Live Location", () => {
  it("Test 6 & FR-04/FR-05: returns device overview with latest location, status, and staleness", async () => {
    const env: Env = { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };

    const reg = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Dash User",
      email: "dash@example.com",
      password: "Password123!",
    });
    const userToken = reg.data.token as string;

    const dev1 = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      {
        device_uuid: "uuid-dash-1",
        device_name: "Pixel Live",
        platform: "android",
      },
      userToken,
    );
    const dev2 = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      {
        device_uuid: "uuid-dash-2",
        device_name: "Offline Phone",
        platform: "android",
      },
      userToken,
    );

    const dev1Id = dev1.data.device.id as string;
    const dev1Token = dev1.data.device_token as string;

    // Send recent location & status for dev1
    const nowIso = new Date().toISOString();
    await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        idempotency_key: "live-1",
        latitude: -6.2,
        longitude: 106.8,
        accuracy: 10,
        recorded_at: nowIso,
      },
      dev1Token,
    );
    await jsonRequest(
      env,
      "/api/device/status",
      "POST",
      {
        battery_level: 85,
        is_charging: true,
        internet_connected: true,
        gps_enabled: null,
        recorded_at: nowIso,
      },
      dev1Token,
    );

    const overview = await jsonRequest(env, "/api/dashboard/overview", "GET", undefined, userToken);
    expect(overview.status).toBe(200);
    expect(overview.data.summary.total_devices).toBe(2);
    expect(overview.data.summary.online_devices).toBe(1);
    expect(overview.data.summary.offline_devices).toBe(1);

    const liveDevice = (overview.data.devices as Array<Record<string, any>>).find((d) => d.id === dev1Id);
    expect(liveDevice?.is_online).toBe(true);
    expect(liveDevice?.latest_location?.latitude).toBe(-6.2);
    expect(liveDevice?.latest_location?.is_stale).toBe(false);
    expect(liveDevice?.latest_status?.battery_level).toBe(85);
    expect(liveDevice?.latest_status?.gps_enabled).toBeNull();

    const singleOverview = await jsonRequest(
      env,
      `/api/devices/${dev2.data.device.id}/overview`,
      "GET",
      undefined,
      userToken,
    );
    expect(singleOverview.status).toBe(200);
    expect(singleOverview.data.device.is_online).toBe(false);
    expect(singleOverview.data.device.latest_location).toBeNull();
  });
});
