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

describe("Phase 5: Location History", () => {
  it("FR-06 & NFR-01: filters by date, orders chronologically by recorded_at, paginates, and isolates users", async () => {
    const env: Env = { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };

    const owner = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "History Owner",
      email: "hist@example.com",
      password: "Password123!",
    });
    const other = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Other User",
      email: "other@example.com",
      password: "Password123!",
    });

    const ownerToken = owner.data.token as string;
    const otherToken = other.data.token as string;

    const dev = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      {
        device_uuid: "uuid-hist-1",
        device_name: "Route Tracker",
        platform: "android",
      },
      ownerToken,
    );
    const deviceId = dev.data.device.id as string;
    const deviceToken = dev.data.device_token as string;

    // Upload out-of-order points (simulating offline sync) across two dates
    await jsonRequest(
      env,
      "/api/device/locations",
      "POST",
      {
        points: [
          {
            idempotency_key: "h-3",
            latitude: -6.23,
            longitude: 106.83,
            recorded_at: "2026-11-27T08:10:00.000Z",
          },
          {
            idempotency_key: "h-1",
            latitude: -6.21,
            longitude: 106.81,
            recorded_at: "2026-11-27T08:00:00.000Z",
          },
          {
            idempotency_key: "h-2",
            latitude: -6.22,
            longitude: 106.82,
            recorded_at: "2026-11-27T08:05:00.000Z",
          },
          {
            idempotency_key: "h-prev-day",
            latitude: -6.19,
            longitude: 106.79,
            recorded_at: "2026-11-26T22:00:00.000Z",
          },
        ],
      },
      deviceToken,
    );

    // Page 1 (limit=2, offset=0) for 2026-11-27
    const page1 = await jsonRequest(
      env,
      `/api/devices/${deviceId}/history?date=2026-11-27&limit=2&offset=0`,
      "GET",
      undefined,
      ownerToken,
    );
    expect(page1.status).toBe(200);
    expect(page1.data.pagination.total).toBe(3);
    expect(page1.data.pagination.has_more).toBe(true);
    expect(page1.data.points).toHaveLength(2);
    // Chronological order preserved despite out-of-order upload
    expect(page1.data.points[0].latitude).toBe(-6.21);
    expect(page1.data.points[1].latitude).toBe(-6.22);

    // Page 2 (limit=2, offset=2)
    const page2 = await jsonRequest(
      env,
      `/api/devices/${deviceId}/history?date=2026-11-27&limit=2&offset=2`,
      "GET",
      undefined,
      ownerToken,
    );
    expect(page2.status).toBe(200);
    expect(page2.data.pagination.has_more).toBe(false);
    expect(page2.data.points).toHaveLength(1);
    expect(page2.data.points[0].latitude).toBe(-6.23);

    // Other user cannot access history
    const forbidden = await jsonRequest(
      env,
      `/api/devices/${deviceId}/history?date=2026-11-27`,
      "GET",
      undefined,
      otherToken,
    );
    expect(forbidden.status).toBe(404);
  });
});
