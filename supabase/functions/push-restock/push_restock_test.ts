// ============================================================
// Contract test for push-restock security and delivery properties.
//
// Validates:
//   - requireCors(req) is called for fail-closed CORS
//   - constantTimeEquals is used for internal key comparison
//   - requireSecret is used for PUSH_RESTOCK_INTERNAL_KEY
//   - the outbox is read unsent-first and marked sent_at after delivery
//   - OneSignal delivery targets external user ids
//
// Run: deno test supabase/functions/push-restock/push_restock_test.ts
// ============================================================

import { assertEquals } from "https://deno.land/std@0.177.0/testing/asserts.ts";

const readFileSync = Deno.readTextFileSync;

const SOURCE_PATH = new URL("index.ts", import.meta.url).pathname.replace(
  /^\/([A-Z]:)/,
  "$1",
);

Deno.test("push-restock uses requireCors for fail-closed CORS", () => {
  const source = readFileSync(SOURCE_PATH);
  assertEquals(
    source.includes("requireCors(req)"),
    true,
    "Function must call requireCors(req) for fail-closed CORS",
  );
});

Deno.test("push-restock uses constantTimeEquals for key comparison", () => {
  const source = readFileSync(SOURCE_PATH);
  assertEquals(
    source.includes("constantTimeEquals"),
    true,
    "Function must use constantTimeEquals from _shared/secrets.ts",
  );
  assertEquals(
    source.includes("providedKey.charCodeAt(i) ^ expectedKey.charCodeAt(i)"),
    false,
    "Function must not have manual constant-time loop",
  );
});

Deno.test("push-restock uses requireSecret for its internal key", () => {
  const source = readFileSync(SOURCE_PATH);
  assertEquals(
    source.includes("requireSecret(req, 'PUSH_RESTOCK_INTERNAL_KEY')"),
    true,
    "Function must use requireSecret for PUSH_RESTOCK_INTERNAL_KEY",
  );
});

Deno.test("push-restock drains the outbox and marks sent rows", () => {
  const source = readFileSync(SOURCE_PATH);
  assertEquals(
    source.includes(".is('sent_at', null)"),
    true,
    "Function must only read unsent outbox rows",
  );
  assertEquals(
    source.includes("sent_at: new Date().toISOString()"),
    true,
    "Function must mark delivered rows",
  );
  assertEquals(
    source.includes(".in('id', sentIds)"),
    true,
    "Function must mark only the rows that were actually delivered",
  );
});

Deno.test("push-restock targets OneSignal external user ids", () => {
  const source = readFileSync(SOURCE_PATH);
  assertEquals(
    source.includes("include_external_user_ids"),
    true,
    "Function must deliver with include_external_user_ids",
  );
  assertEquals(
    source.includes("include_player_ids"),
    false,
    "Function must not use legacy include_player_ids",
  );
  assertEquals(
    source.includes("reason: 'push_not_configured'"),
    true,
    "Missing OneSignal secrets must skip cleanly without marking rows",
  );
});
