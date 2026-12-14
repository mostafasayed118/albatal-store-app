import { assertEquals } from "https://deno.land/std@0.177.0/testing/asserts.ts";
import {
  extractFromOcrText,
  normaliseOcrText,
  ocrAssistEnabled,
} from "./ocr.ts";

Deno.test("Arabic-Indic digits and separators normalise", () => {
  assertEquals(normaliseOcrText("٢٬٤٥٠٫٥٠"), "2450.50");
  assertEquals(normaliseOcrText("۱٬۲۰۰"), "1200");
});

Deno.test("amounts parse to minor units and match the order total", () => {
  const result = extractFromOcrText(
    "تم تحويل ٢٬٤٥٠٫٠٠ جنيه إلى حساب البطل",
    245000,
  );
  assertEquals(result.amountsMinor.includes(245000), true);
  assertEquals(result.matchesTotal, true);
});

Deno.test("latin receipt amounts parse without the currency word", () => {
  const result = extractFromOcrText(
    "InstaPay transfer\nAmount: 2,450.00 EGP\nRef: 998877665544",
    245000,
  );
  assertEquals(result.amountsMinor.includes(245000), true);
  assertEquals(result.references.includes("998877665544"), true);
  assertEquals(result.matchesTotal, true);
});

Deno.test("a different amount does not claim a match", () => {
  const result = extractFromOcrText("Amount: 100.00 EGP", 245000);
  assertEquals(result.matchesTotal, false);
});

Deno.test("Arabic reference labels are picked up", () => {
  const result = extractFromOcrText(
    "رقم العملية: 123456789\nالمبلغ 300.00",
    30000,
  );
  assertEquals(result.references.includes("123456789"), true);
});

Deno.test("card-like long numbers are bounded out of the amount list", () => {
  const result = extractFromOcrText("card 1234567890123456 total 50.00", 5000);
  assertEquals(result.amountsMinor.includes(5000), true);
  assertEquals(result.amountsMinor.includes(123456789012345600), false);
});

Deno.test("the third-party OCR assist is opt-in only", () => {
  assertEquals(ocrAssistEnabled("true"), true);
  assertEquals(ocrAssistEnabled("false"), false);
  assertEquals(ocrAssistEnabled("TRUE"), false);
  assertEquals(ocrAssistEnabled("1"), false);
  assertEquals(ocrAssistEnabled(""), false);
  assertEquals(ocrAssistEnabled(undefined), false);
});
