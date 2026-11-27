export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, DELETE, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, Authorization",
    },
  });
}

export function errorResponse(message: string, status: number, code?: string): Response {
  return jsonResponse(
    {
      error: message,
      ...(code ? { code } : {}),
    },
    status,
  );
}

export async function parseJsonBody<T extends Record<string, unknown>>(
  request: Request,
): Promise<{ ok: true; data: T } | { ok: false; response: Response }> {
  try {
    const data = (await request.json()) as unknown;
    if (!data || typeof data !== "object" || Array.isArray(data)) {
      return { ok: false, response: errorResponse("Request body must be a JSON object", 400, "INVALID_JSON") };
    }
    return { ok: true, data: data as T };
  } catch {
    return { ok: false, response: errorResponse("Invalid JSON request body", 400, "INVALID_JSON") };
  }
}

export function extractBearerToken(request: Request): string | null {
  const header = request.headers.get("Authorization");
  if (!header) return null;
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  return match ? match[1].trim() : null;
}

export function isNonEmptyString(value: unknown, maxLength = 255): value is string {
  return typeof value === "string" && value.trim().length > 0 && value.trim().length <= maxLength;
}

export function isValidEmail(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const trimmed = value.trim().toLowerCase();
  return trimmed.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(trimmed);
}
