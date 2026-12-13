import { beforeEach, describe, expect, it } from "vitest";
import worker from "../src/index";
import { resetRateLimitsForTest } from "../src/lib/rate_limit";
import type { Env } from "../src/types";
import { createTestD1 } from "./helpers/d1-sqlite";

async function jsonRequest(
  env: Env,
  path: string,
  method: string,
  body?: unknown,
  token?: string,
  ip = "198.51.100.1",
): Promise<{ status: number; data: Record<string, any> }> {
  const headers: Record<string, string> = {
    "CF-Connecting-IP": ip,
  };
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

describe("Phase 6: Multi-Device & Security Verification", () => {
  beforeEach(() => {
    resetRateLimitsForTest();
  });

  it("supports multi-device tracking for one owner without cross-contamination", async () => {
    const env: Env = { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };

    const reg = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Fleet Owner",
      email: "fleet@example.com",
      password: "Password123!",
    });
    const userToken = reg.data.token as string;

    const d1 = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      { device_uuid: "multi-1", device_name: "Phone One", platform: "android" },
      userToken,
    );
    const d2 = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      { device_uuid: "multi-2", device_name: "Phone Two", platform: "android" },
      userToken,
    );

    const now = new Date().toISOString();
    await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      { idempotency_key: "m1-a", latitude: -6.1, longitude: 106.7, recorded_at: now },
      d1.data.device_token,
    );
    await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      { idempotency_key: "m2-a", latitude: -6.3, longitude: 106.9, recorded_at: now },
      d2.data.device_token,
    );

    const overview = await jsonRequest(env, "/api/dashboard/overview", "GET", undefined, userToken);
    expect(overview.status).toBe(200);
    expect(overview.data.summary.total_devices).toBe(2);
    expect(overview.data.summary.online_devices).toBe(2);

    const list = overview.data.devices as Array<Record<string, any>>;
    const p1 = list.find((x) => x.id === d1.data.device.id);
    const p2 = list.find((x) => x.id === d2.data.device.id);
    expect(p1?.latest_location?.latitude).toBe(-6.1);
    expect(p2?.latest_location?.latitude).toBe(-6.3);
  });

  it("rejects invalid coordinates and enforces auth rate limiting (429)", async () => {
    const env: Env = { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };

    const reg = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Sec User",
      email: "sec@example.com",
      password: "Password123!",
    });
    const dev = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      { device_uuid: "sec-1", device_name: "Sec Phone", platform: "android" },
      reg.data.token,
    );

    const badLat = await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        idempotency_key: "bad-lat",
        latitude: 120,
        longitude: 106.8,
        recorded_at: new Date().toISOString(),
      },
      dev.data.device_token,
    );
    expect(badLat.status).toBe(400);

    // Exhaust auth rate limit (20 req/min per IP)
    let limitedStatus = 0;
    for (let i = 0; i < 25; i++) {
      const res = await jsonRequest(
        env,
        "/api/auth/login",
        "POST",
        { email: "sec@example.com", password: "WrongPassword" },
        undefined,
        "203.0.113.50",
      );
      if (res.status === 429) {
        limitedStatus = res.status;
        break;
      }
    }
    expect(limitedStatus).toBe(429);
  });
});
