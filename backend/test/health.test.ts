import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import worker from "../src/index";
import type { Env } from "../src/types";

function createMockEnv(shouldFail = false): Env {
  const db = {
    prepare: () => ({
      first: async () => {
        if (shouldFail) {
          throw new Error("D1 connection failed");
        }
        return { ok: 1 };
      },
    }),
  } as unknown as D1Database;

  return { DB: db };
}

describe("GET /api/health", () => {
  it("returns 200 ok when database responds", async () => {
    const req = new Request("https://example.com/api/health", { method: "GET" });
    const res = await worker.fetch(req, createMockEnv(false));
    const body = (await res.json()) as Record<string, unknown>;

    expect(res.status).toBe(200);
    expect(body.status).toBe("ok");
    expect(body.service).toBe("mytrack-api");
    expect(body.database).toBe("connected");
    expect(typeof body.timestamp).toBe("string");
  });

  it("returns 503 when database check fails", async () => {
    const req = new Request("https://example.com/api/health", { method: "GET" });
    const res = await worker.fetch(req, createMockEnv(true));
    const body = (await res.json()) as Record<string, unknown>;

    expect(res.status).toBe(503);
    expect(body.status).toBe("error");
    expect(body.database).toBe("disconnected");
  });

  it("returns 404 for unknown routes", async () => {
    const req = new Request("https://example.com/api/unknown", { method: "GET" });
    const res = await worker.fetch(req, createMockEnv(false));

    expect(res.status).toBe(404);
  });
});

describe("Database Schema Migration", () => {
  it("contains all 7 core ERD tables", () => {
    const sql = readFileSync(
      resolve(__dirname, "../migrations/0001_initial_schema.sql"),
      "utf-8",
    );

    const expectedTables = [
      "users",
      "devices",
      "device_credentials",
      "tracking_sessions",
      "location_points",
      "device_status",
      "device_settings",
    ];

    for (const table of expectedTables) {
      expect(sql).toContain(`CREATE TABLE IF NOT EXISTS ${table}`);
    }
  });
});
