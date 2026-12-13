import { webcrypto } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { MANUAL_USERS } from "./manual-users.mjs";

const PBKDF2_ITERATIONS = 100_000;
const SALT_BYTES = 16;
const HASH_BITS = 256;

function toHex(bytes) {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function hashPassword(password) {
  const salt = webcrypto.getRandomValues(new Uint8Array(SALT_BYTES));
  const keyMaterial = await webcrypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(password),
    "PBKDF2",
    false,
    ["deriveBits"],
  );
  const derived = await webcrypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      salt,
      iterations: PBKDF2_ITERATIONS,
      hash: "SHA-256",
    },
    keyMaterial,
    HASH_BITS,
  );
  return `pbkdf2_sha256$${PBKDF2_ITERATIONS}$${toHex(salt)}$${toHex(new Uint8Array(derived))}`;
}

function sqlString(value) {
  return `'${String(value).replace(/'/g, "''")}'`;
}

async function main() {
  const targetFlag = process.argv.includes("--remote") ? "--remote" : "--local";

  if (!Array.isArray(MANUAL_USERS) || MANUAL_USERS.length === 0) {
    console.log("No users defined in backend/scripts/manual-users.mjs. Nothing to sync.");
    return;
  }

  const now = new Date().toISOString();
  const statements = [];

  for (const user of MANUAL_USERS) {
    const name = String(user.name || "").trim();
    const email = String(user.email || "").trim().toLowerCase();
    const password = String(user.password || "");

    if (!name || !email.includes("@") || password.length < 8) {
      throw new Error(`Invalid user entry for email "${email}": name, valid email, and password (>= 8 chars) required.`);
    }

    const id = webcrypto.randomUUID();
    const passwordHash = await hashPassword(password);

    statements.push(
      `INSERT INTO users (id, name, email, password_hash, created_at, updated_at)
       VALUES (${sqlString(id)}, ${sqlString(name)}, ${sqlString(email)}, ${sqlString(passwordHash)}, ${sqlString(now)}, ${sqlString(now)})
       ON CONFLICT(email) DO UPDATE SET
         name = excluded.name,
         password_hash = excluded.password_hash,
         updated_at = excluded.updated_at;`,
    );
  }

  const tempDir = mkdtempSync(join(tmpdir(), "mytracker-users-"));
  const sqlFile = join(tempDir, "sync-users.sql");
  writeFileSync(sqlFile, statements.join("\n"), "utf8");

  try {
    console.log(`Syncing ${MANUAL_USERS.length} manual user(s) to mytrack-db (${targetFlag})...`);
    execFileSync(
      process.platform === "win32" ? "npx.cmd" : "npx",
      ["wrangler", "d1", "execute", "mytrack-db", targetFlag, "--file", sqlFile],
      { stdio: "inherit" },
    );
    console.log("Manual users synced successfully.");
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(1);
});
