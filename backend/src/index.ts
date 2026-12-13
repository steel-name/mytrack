import { errorResponse, jsonResponse } from "./lib/http";
import { checkRateLimit } from "./lib/rate_limit";
import { handleGetMe, handleLogin, handleLogout, handleRegister } from "./routes/auth";
import {
  handleDeleteDevice,
  handleDeviceMe,
  handleEnrollDevice,
  handleGetDevice,
  handleListDevices,
  handleRegisterDevice,
  handleRevokeDevice,
} from "./routes/devices";
import { handleIngestLocations } from "./routes/locations";
import {
  handleGetDeviceSettingsForDevice,
  handleReportDeviceStatus,
  handleStartSession,
  handleStopSession,
  handleUpdateDeviceSettings,
} from "./routes/device_telemetry";
import { handleDashboardOverview, handleDeviceOverview } from "./routes/dashboard";
import { handleDeviceHistory } from "./routes/history";
import type { Env } from "./types";

const SERVICE_NAME = "mytrack-api";
const SERVICE_VERSION = "1.0.0";

async function handleHealth(env: Env): Promise<Response> {
  const timestamp = new Date().toISOString();

  try {
    const result = await env.DB.prepare("SELECT 1 AS ok").first<{ ok: number }>();
    if (!result || result.ok !== 1) {
      return jsonResponse(
        {
          status: "degraded",
          service: SERVICE_NAME,
          version: SERVICE_VERSION,
          database: "error",
          timestamp,
        },
        503,
      );
    }

    return jsonResponse({
      status: "ok",
      service: SERVICE_NAME,
      version: SERVICE_VERSION,
      database: "connected",
      timestamp,
    });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Database check failed";
    return jsonResponse(
      {
        status: "error",
        service: SERVICE_NAME,
        version: SERVICE_VERSION,
        database: "disconnected",
        error: message,
        timestamp,
      },
      503,
    );
  }
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, {
        status: 204,
        headers: {
          "Access-Control-Allow-Origin": "*",
          "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, DELETE, OPTIONS",
          "Access-Control-Allow-Headers": "Content-Type, Authorization",
        },
      });
    }

    const url = new URL(request.url);
    const { pathname } = url;
    const method = request.method;
    const clientIp = request.headers.get("CF-Connecting-IP") ?? "local";

    // Rate limit auth endpoints (20 req/min per IP) and device ingestion (120 req/min per IP)
    if (pathname.startsWith("/api/auth/")) {
      const rl = checkRateLimit(`auth:${clientIp}`, 20, 60_000);
      if (!rl.allowed) return rl.response;
    } else if (pathname.startsWith("/api/device/")) {
      const rl = checkRateLimit(`device:${clientIp}`, 120, 60_000);
      if (!rl.allowed) return rl.response;
    }

    // Health check
    if (method === "GET" && pathname === "/api/health") {
      return handleHealth(env);
    }

    // User Authentication (Phase 2)
    if (method === "POST" && pathname === "/api/auth/register") {
      return handleRegister(request, env);
    }
    if (method === "POST" && pathname === "/api/auth/login") {
      return handleLogin(request, env);
    }
    if (method === "POST" && pathname === "/api/auth/logout") {
      return handleLogout(request, env);
    }
    if (method === "GET" && pathname === "/api/auth/me") {
      return handleGetMe(request, env);
    }

    // Dashboard Overview (Phase 4)
    if (method === "GET" && pathname === "/api/dashboard/overview") {
      return handleDashboardOverview(request, env);
    }

    const deviceOverviewMatch = /^\/api\/devices\/([^/]+)\/overview$/.exec(pathname);
    if (method === "GET" && deviceOverviewMatch) {
      return handleDeviceOverview(request, env, deviceOverviewMatch[1]);
    }

    const deviceHistoryMatch = /^\/api\/devices\/([^/]+)\/history$/.exec(pathname);
    if (method === "GET" && deviceHistoryMatch) {
      return handleDeviceHistory(request, env, deviceHistoryMatch[1]);
    }

    // Device Registration & Management (Phase 2)
    if (method === "POST" && pathname === "/api/devices") {
      return handleRegisterDevice(request, env);
    }
    if (method === "POST" && pathname === "/api/device/enroll") {
      return handleEnrollDevice(request, env);
    }
    if (method === "GET" && pathname === "/api/devices") {
      return handleListDevices(request, env);
    }
    if (method === "GET" && pathname === "/api/device/me") {
      return handleDeviceMe(request, env);
    }
    if (method === "POST" && pathname === "/api/device/locations") {
      return handleIngestLocations(request, env);
    }
    if (method === "POST" && pathname === "/api/device/status") {
      return handleReportDeviceStatus(request, env);
    }
    if (method === "GET" && pathname === "/api/device/settings") {
      return handleGetDeviceSettingsForDevice(request, env);
    }

    const deviceSettingsMatch = /^\/api\/devices\/([^/]+)\/settings$/.exec(pathname);
    if (method === "PUT" && deviceSettingsMatch) {
      return handleUpdateDeviceSettings(request, env, deviceSettingsMatch[1]);
    }

    const sessionStartMatch = /^\/api\/devices\/([^/]+)\/sessions\/start$/.exec(pathname);
    if (method === "POST" && sessionStartMatch) {
      return handleStartSession(request, env, sessionStartMatch[1]);
    }

    const sessionStopMatch = /^\/api\/devices\/([^/]+)\/sessions\/stop$/.exec(pathname);
    if (method === "POST" && sessionStopMatch) {
      return handleStopSession(request, env, sessionStopMatch[1]);
    }

    const deviceRevokeMatch = /^\/api\/devices\/([^/]+)\/revoke$/.exec(pathname);
    if (method === "POST" && deviceRevokeMatch) {
      return handleRevokeDevice(request, env, deviceRevokeMatch[1]);
    }

    const deviceMatch = /^\/api\/devices\/([^/]+)$/.exec(pathname);
    if (deviceMatch) {
      if (method === "GET") {
        return handleGetDevice(request, env, deviceMatch[1]);
      }
      if (method === "DELETE") {
        return handleDeleteDevice(request, env, deviceMatch[1]);
      }
    }

    return errorResponse("Not Found", 404, "NOT_FOUND");
  },
};
