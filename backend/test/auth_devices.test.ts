import { describe, expect, it } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/types";
import { createTestD1 } from "./helpers/d1-sqlite";

function createEnv(): Env {
  return { DB: createTestD1(), ALLOW_PUBLIC_REGISTRATION: "true" };
}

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

describe("Phase 2: Authentication & Device Registration", () => {
  it("Rejects public registration when ALLOW_PUBLIC_REGISTRATION is not enabled", async () => {
    const prodEnv: Env = { DB: createTestD1() };
    const reg = await jsonRequest(prodEnv, "/api/auth/register", "POST", {
      name: "Public User",
      email: "public@example.com",
      password: "Password123!",
    });
    expect(reg.status).toBe(403);
    expect(reg.data.code).toBe("REGISTRATION_DISABLED");
  });

  it("Test 1 & 2 & 3: registers user, logs in with valid credentials, rejects wrong password", async () => {
    const env = createEnv();

    // Test 1: Registration succeeds
    const reg = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Alice",
      email: "alice@example.com",
      password: "Password123!",
    });
    expect(reg.status).toBe(201);
    expect(reg.data.user.email).toBe("alice@example.com");
    expect(reg.data.token).toMatch(/^myt_usr_/);

    // Duplicate email rejected
    const dup = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Alice 2",
      email: "alice@example.com",
      password: "Password123!",
    });
    expect(dup.status).toBe(409);

    // Test 2: Login with valid credentials
    const login = await jsonRequest(env, "/api/auth/login", "POST", {
      email: "alice@example.com",
      password: "Password123!",
    });
    expect(login.status).toBe(200);
    expect(login.data.token).toMatch(/^myt_usr_/);

    // Test 3: Login with wrong password fails
    const badLogin = await jsonRequest(env, "/api/auth/login", "POST", {
      email: "alice@example.com",
      password: "WrongPassword",
    });
    expect(badLogin.status).toBe(401);
  });

  it("FR-01: revokes token on logout and rejects reused token", async () => {
    const env = createEnv();
    const reg = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "Bob",
      email: "bob@example.com",
      password: "Password123!",
    });
    const token = reg.data.token as string;

    const meBefore = await jsonRequest(env, "/api/auth/me", "GET", undefined, token);
    expect(meBefore.status).toBe(200);
    expect(meBefore.data.user.email).toBe("bob@example.com");

    const logout = await jsonRequest(env, "/api/auth/logout", "POST", undefined, token);
    expect(logout.status).toBe(200);

    const meAfter = await jsonRequest(env, "/api/auth/me", "GET", undefined, token);
    expect(meAfter.status).toBe(401);
  });

  it("Test 4, 11, 12, 13: registers device, enforces user isolation, revokes & deletes device", async () => {
    const env = createEnv();

    const userA = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "User A",
      email: "a@example.com",
      password: "Password123!",
    });
    const userB = await jsonRequest(env, "/api/auth/register", "POST", {
      name: "User B",
      email: "b@example.com",
      password: "Password123!",
    });
    const tokenA = userA.data.token as string;
    const tokenB = userB.data.token as string;

    // Test 4: Register new device
    const devReg = await jsonRequest(
      env,
      "/api/devices",
      "POST",
      {
        device_uuid: "uuid-pixel-9-001",
        device_name: "Pixel 9",
        manufacturer: "Google",
        platform: "android",
        model: "Pixel 9 Pro",
      },
      tokenA,
    );
    expect(devReg.status).toBe(201);
    expect(devReg.data.device.device_name).toBe("Pixel 9");
    expect(devReg.data.device_token).toMatch(/^myt_dev_/);

    const deviceId = devReg.data.device.id as string;
    const deviceToken = devReg.data.device_token as string;

    // Device can authenticate with its token
    const devMe = await jsonRequest(env, "/api/device/me", "GET", undefined, deviceToken);
    expect(devMe.status).toBe(200);
    expect(devMe.data.device.id).toBe(deviceId);

    // Test 13: User B cannot read or delete User A's device
    const listB = await jsonRequest(env, "/api/devices", "GET", undefined, tokenB);
    expect(listB.status).toBe(200);
    expect(listB.data.devices).toHaveLength(0);

    const getOther = await jsonRequest(env, `/api/devices/${deviceId}`, "GET", undefined, tokenB);
    expect(getOther.status).toBe(404);

    const delOther = await jsonRequest(env, `/api/devices/${deviceId}`, "DELETE", undefined, tokenB);
    expect(delOther.status).toBe(404);

    // Test 11 & 12: Revoking / deleting device blocks its device token
    const revoke = await jsonRequest(env, `/api/devices/${deviceId}/revoke`, "POST", undefined, tokenA);
    expect(revoke.status).toBe(200);

    const devMeRevoked = await jsonRequest(env, "/api/device/me", "GET", undefined, deviceToken);
    expect(devMeRevoked.status).toBe(401);

    const del = await jsonRequest(env, `/api/devices/${deviceId}`, "DELETE", undefined, tokenA);
    expect(del.status).toBe(200);

    const listAAfter = await jsonRequest(env, "/api/devices", "GET", undefined, tokenA);
    expect(listAAfter.data.devices).toHaveLength(0);
  });
});
