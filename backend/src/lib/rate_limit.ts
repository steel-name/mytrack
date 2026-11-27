import { errorResponse } from "./http";

interface Bucket {
  count: number;
  resetAtMs: number;
}

const buckets = new Map<string, Bucket>();

export function checkRateLimit(
  key: string,
  maxRequests: number,
  windowMs: number,
  nowMs = Date.now(),
): { allowed: true } | { allowed: false; response: Response } {
  const existing = buckets.get(key);
  if (!existing || existing.resetAtMs <= nowMs) {
    buckets.set(key, { count: 1, resetAtMs: nowMs + windowMs });
    return { allowed: true };
  }

  if (existing.count >= maxRequests) {
    const retryAfterSec = Math.max(1, Math.ceil((existing.resetAtMs - nowMs) / 1000));
    const res = errorResponse("Too many requests, please try again later", 429, "RATE_LIMITED");
    res.headers.set("Retry-After", String(retryAfterSec));
    return { allowed: false, response: res };
  }

  existing.count += 1;
  return { allowed: true };
}

export function resetRateLimitsForTest(): void {
  buckets.clear();
}
