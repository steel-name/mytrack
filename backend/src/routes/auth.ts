import { generateToken, hashPassword, hashToken, verifyPassword } from "../lib/crypto";
import { errorResponse, isNonEmptyString, isValidEmail, jsonResponse, parseJsonBody } from "../lib/http";
import { authenticateUser } from "../middleware/auth";
import type { Env } from "../types";

const SESSION_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const MIN_PASSWORD_LENGTH = 8;

interface UserRow {
  id: string;
  name: string;
  email: string;
  password_hash: string;
  created_at: string;
  updated_at: string;
}

async function createSession(env: Env, userId: string): Promise<{ token: string; expiresAt: string }> {
  const token = generateToken("myt_usr_");
  const tokenHash = await hashToken(token);
  const now = new Date();
  const expiresAt = new Date(now.getTime() + SESSION_TTL_MS).toISOString();

  await env.DB.prepare(
    `INSERT INTO user_sessions (id, user_id, token_hash, created_at, expires_at, revoked_at)
     VALUES (?, ?, ?, ?, ?, NULL)`,
  )
    .bind(crypto.randomUUID(), userId, tokenHash, now.toISOString(), expiresAt)
    .run();

  return { token, expiresAt };
}

export async function handleRegister(request: Request, env: Env): Promise<Response> {
  if (env.ALLOW_PUBLIC_REGISTRATION !== "true") {
    return errorResponse(
      "Public registration is disabled. Accounts are provisioned manually.",
      403,
      "REGISTRATION_DISABLED",
    );
  }

  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const { name, email, password } = parsed.data;
  if (!isNonEmptyString(name, 100)) {
    return errorResponse("Name is required (max 100 characters)", 400, "VALIDATION_ERROR");
  }
  if (!isValidEmail(email)) {
    return errorResponse("Valid email is required", 400, "VALIDATION_ERROR");
  }
  if (typeof password !== "string" || password.length < MIN_PASSWORD_LENGTH || password.length > 128) {
    return errorResponse("Password must be between 8 and 128 characters", 400, "VALIDATION_ERROR");
  }

  const normalizedEmail = email.trim().toLowerCase();
  const existing = await env.DB.prepare("SELECT id FROM users WHERE email = ?")
    .bind(normalizedEmail)
    .first<{ id: string }>();

  if (existing) {
    return errorResponse("Email is already registered", 409, "EMAIL_EXISTS");
  }

  const userId = crypto.randomUUID();
  const now = new Date().toISOString();
  const passwordHash = await hashPassword(password);

  await env.DB.prepare(
    `INSERT INTO users (id, name, email, password_hash, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?)`,
  )
    .bind(userId, name.trim(), normalizedEmail, passwordHash, now, now)
    .run();

  const session = await createSession(env, userId);

  return jsonResponse(
    {
      user: {
        id: userId,
        name: name.trim(),
        email: normalizedEmail,
        created_at: now,
      },
      token: session.token,
      expires_at: session.expiresAt,
    },
    201,
  );
}

export async function handleLogin(request: Request, env: Env): Promise<Response> {
  const parsed = await parseJsonBody(request);
  if (!parsed.ok) return parsed.response;

  const { email, password } = parsed.data;
  if (!isValidEmail(email) || typeof password !== "string" || password.length === 0) {
    return errorResponse("Email and password are required", 400, "VALIDATION_ERROR");
  }

  const normalizedEmail = email.trim().toLowerCase();
  const user = await env.DB.prepare(
    "SELECT id, name, email, password_hash, created_at, updated_at FROM users WHERE email = ?",
  )
    .bind(normalizedEmail)
    .first<UserRow>();

  if (!user) {
    return errorResponse("Invalid email or password", 401, "INVALID_CREDENTIALS");
  }

  const valid = await verifyPassword(password, user.password_hash);
  if (!valid) {
    return errorResponse("Invalid email or password", 401, "INVALID_CREDENTIALS");
  }

  const session = await createSession(env, user.id);

  return jsonResponse({
    user: {
      id: user.id,
      name: user.name,
      email: user.email,
      created_at: user.created_at,
    },
    token: session.token,
    expires_at: session.expiresAt,
  });
}

export async function handleLogout(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  const now = new Date().toISOString();
  await env.DB.prepare("UPDATE user_sessions SET revoked_at = ? WHERE id = ?")
    .bind(now, auth.user.sessionId)
    .run();

  return jsonResponse({ status: "logged_out" });
}

export async function handleGetMe(request: Request, env: Env): Promise<Response> {
  const auth = await authenticateUser(request, env);
  if (!auth.ok) return auth.response;

  return jsonResponse({
    user: {
      id: auth.user.id,
      name: auth.user.name,
      email: auth.user.email,
    },
  });
}
