// ============================================================
// Contract test for ocr-instapay-proof security properties.
//
// Source-level analysis, same idiom as instapay-review: the OCR
// assist is admin-only, reads the proof through the service role
// AFTER the admin gate, never writes, and fails closed when its
// key is missing. The parsed values are hints; approval stays in
// instapay-review.
//
// Run: deno test --allow-read supabase/functions/ocr-instapay-proof/
// ============================================================

const SOURCE_PATH = new URL("index.ts", import.meta.url);
const source = await Deno.readTextFile(SOURCE_PATH);

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message);
}

function assertIncludes(text: string, fragment: string, message: string): void {
  assert(text.includes(fragment), `${message}: missing ${fragment}`);
}

function assertNotIncludes(
  text: string,
  fragment: string,
  message: string,
): void {
  assert(!text.includes(fragment), `${message}: found ${fragment}`);
}

Deno.test("ocr requires authentication", () => {
  assertIncludes(
    source,
    'req.headers.get("Authorization")',
    "must read the Authorization header",
  );
  assertIncludes(source, "Unauthorized", "a bad JWT must be refused");
  assertIncludes(source, "Authentication required", "a missing JWT is a 401");
});

Deno.test("the admin gate runs before any privileged read", () => {
  const adminAt = source.indexOf('.from("profiles")');
  const serviceAt = source.indexOf('Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")');
  const proofAt = source.indexOf('.from("instapay_proofs")');
  assert(adminAt >= 0, "must read the caller's profile");
  assert(serviceAt >= 0, "must read the service-role key");
  assert(proofAt >= 0, "must resolve the proof row");
  assert(adminAt < proofAt, "the admin check must precede the proof read");
  assertIncludes(source, "Forbidden", "a non-admin must be refused");
});

Deno.test("the function never writes or decides the review", () => {
  assertNotIncludes(source, ".insert(", "the OCR assist must not insert");
  assertNotIncludes(source, ".update(", "the OCR assist must not update");
  assertNotIncludes(source, ".delete(", "the OCR assist must not delete");
  assertNotIncludes(
    source,
    ".rpc(",
    "the OCR assist must not call a write RPC",
  );
  assertNotIncludes(
    source,
    "review_instapay_proof",
    "approval stays in instapay-review",
  );
});

Deno.test("the image path comes from the database, not the request body", () => {
  assertIncludes(
    source,
    '.select("id, payment_id, storage_path")',
    "the proof row must be resolved server-side",
  );
  assertIncludes(
    source,
    ".download(proof.storage_path)",
    "the download must use the stored path",
  );
  // The only body field the function accepts.
  assertIncludes(source, "body.proof_id", "proof_id is the allowed body field");
  assertNotIncludes(
    source,
    "body.storage_path",
    "a caller must not choose the storage path",
  );
});

Deno.test("fail closed when the OCR key is missing", () => {
  assertIncludes(
    source,
    'Deno.env.get("OCR_SPACE_API_KEY")',
    "the key must come from the function secret",
  );
  assertIncludes(
    source,
    "OCR not configured",
    "a missing key must return a stable failure",
  );
  const keyAt = source.indexOf('Deno.env.get("OCR_SPACE_API_KEY")');
  const fetchAt = source.indexOf("https://api.ocr.space/parse/image");
  assert(
    keyAt >= 0 && fetchAt > keyAt,
    "the key must be resolved before the OCR call",
  );
});

Deno.test("the third-party OCR call is opt-in and off by default", () => {
  assertIncludes(
    source,
    'Deno.env.get("OCR_INSTAPAY_ENABLED")',
    "the deployment gate must be read",
  );
  assertIncludes(
    source,
    "ocrAssistEnabled",
    "the gate must be parsed by the tested helper",
  );
  assertIncludes(
    source,
    "ocr_disabled",
    "a disabled deployment must answer cleanly",
  );
  const flagAt = source.indexOf('Deno.env.get("OCR_INSTAPAY_ENABLED")');
  const downloadAt = source.indexOf(".download(proof.storage_path)");
  const uploadAt = source.indexOf("https://api.ocr.space/parse/image");
  assert(flagAt >= 0, "the flag must be read");
  assert(
    downloadAt > flagAt && uploadAt > flagAt,
    "no proof image may be downloaded or uploaded before the opt-in gate",
  );
});

Deno.test("the key is never logged", () => {
  const consoleLines = source
    .split("\n")
    .filter((line) => line.includes("console."));
  assert(consoleLines.length > 0, "failures are logged");
  for (const line of consoleLines) {
    // Naming the missing secret is fine; interpolating any value is not.
    assert(!line.includes("apiKey"), "no console line may include the key");
    assert(!line.includes("${"), "no console line may interpolate a value");
  }
});

Deno.test("extraction is delegated to the pure parser", () => {
  assertIncludes(
    source,
    "extractFromOcrText",
    "the parser must own the number rules",
  );
  assertIncludes(
    source,
    "matches_total",
    "the response carries the match hint",
  );
  // The raw page text exists only to feed the parser; nothing else may
  // forward it, so a hostile receipt cannot inject copy into the admin UI.
  assertIncludes(
    source,
    "extractFromOcrText(text, totalMinor)",
    "raw text is only handed to the parser",
  );
  assertNotIncludes(
    source,
    "ParsedText: text",
    "raw text must not be part of a response",
  );
});
