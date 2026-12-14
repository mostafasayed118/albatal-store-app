// ============================================================
// Pure extraction helpers for InstaPay receipt OCR.
//
// Kept separate from index.ts so the parsing rules are unit-tested
// without a network, a database or OCR.space.
//
// Input is UNTRUSTED text returned by a third party. The helpers only
// produce numbers and reference strings; no text is echoed back to the
// admin UI.
// ============================================================

export interface OcrExtraction {
  amountsMinor: number[];
  references: string[];
  matchesTotal: boolean;
}

const ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩";
const EXTENDED_ARABIC_DIGITS = "۰۱۲۳۴۵۶۷۸۹";

/// Deployment gate for the InstaPay OCR assist.
///
/// The proof image is customer bank data and OCR.space is a third party,
/// so the assist stays off unless the deployment explicitly sets
/// `OCR_INSTAPAY_ENABLED=true`. Only the exact lowercase value enables it;
/// anything else (unset, "1", "TRUE") keeps the disabled default.
export function ocrAssistEnabled(flag: string | undefined | null): boolean {
  return flag === "true";
}

/// Arabic-Indic digits become ASCII; group separators are dropped and the
/// Arabic decimal separator becomes a dot, so one number grammar covers
/// both scripts.
export function normaliseOcrText(raw: string): string {
  return raw
    .replace(/[٠-٩]/g, (digit) => String(ARABIC_DIGITS.indexOf(digit)))
    .replace(/[۰-۹]/g, (digit) => String(EXTENDED_ARABIC_DIGITS.indexOf(digit)))
    .replace(/[٬,]/g, "")
    .replace(/٫/g, ".");
}

/// Every plausible money value in the text, in minor units (piasters),
/// unique and ascending. Bounded to 1,000,000 EGP so card numbers and
/// timestamps cannot masquerade as amounts.
export function extractAmountsMinor(normalised: string): number[] {
  const found = new Set<number>();
  for (const match of normalised.matchAll(/\d+(?:\.\d{1,2})?/g)) {
    const value = Number(match[0]);
    if (!Number.isFinite(value) || value <= 0 || value > 1_000_000) continue;
    found.add(Math.round(value * 100));
  }
  return [...found].sort((a, b) => a - b);
}

/// Reference candidates: the digits after a ref/transaction/مرجع label, plus
/// any standalone 8-24 digit run (InstaPay references are long).
export function extractReferences(normalised: string): string[] {
  const found = new Set<string>();
  const labelled =
    /(?:ref(?:erence)?|transaction\s*id|رقم\s*(?:العملي(?:ة|ه)|المرجع|الحوالة)|مرجع)[^\d]{0,12}(\d{6,24})/gi;
  for (const match of normalised.matchAll(labelled)) found.add(match[1]);
  for (const match of normalised.matchAll(/(?<!\d)\d{8,24}(?!\d)/g)) {
    found.add(match[0]);
  }
  return [...found];
}

export function extractFromOcrText(
  raw: string,
  totalMinor: number | null,
): OcrExtraction {
  const normalised = normaliseOcrText(raw);
  const amountsMinor = extractAmountsMinor(normalised);
  return {
    amountsMinor,
    references: extractReferences(normalised),
    matchesTotal: totalMinor !== null && amountsMinor.includes(totalMinor),
  };
}
