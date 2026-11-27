import { readFileSync } from "node:fs";
import { resolve } from "node:path";
// @ts-expect-error node:sqlite is experimental in Node 22
import { DatabaseSync } from "node:sqlite";

export function createTestD1(): D1Database {
  const sqlite = new DatabaseSync(":memory:");
  const migrationsDir = resolve(__dirname, "../../migrations");
  const m1 = readFileSync(resolve(migrationsDir, "0001_initial_schema.sql"), "utf-8");
  const m2 = readFileSync(resolve(migrationsDir, "0002_user_sessions.sql"), "utf-8");
  sqlite.exec(m1);
  sqlite.exec(m2);

  function makeStatement(query: string, boundParams: unknown[] = []) {
    return {
      bind(...params: unknown[]) {
        return makeStatement(query, params);
      },
      async first<T = unknown>(): Promise<T | null> {
        const stmt = sqlite.prepare(query);
        const row = stmt.get(...boundParams);
        return (row ?? null) as T | null;
      },
      async all<T = unknown>(): Promise<{ results: T[]; success: boolean }> {
        const stmt = sqlite.prepare(query);
        const rows = stmt.all(...boundParams);
        return { results: rows as T[], success: true };
      },
      async run(): Promise<{ success: boolean }> {
        const stmt = sqlite.prepare(query);
        stmt.run(...boundParams);
        return { success: true };
      },
    };
  }

  return {
    prepare(query: string) {
      return makeStatement(query);
    },
    async batch(statements: Array<{ run: () => Promise<unknown> }>) {
      const results = [];
      for (const s of statements) {
        results.push(await s.run());
      }
      return results;
    },
  } as unknown as D1Database;
}
