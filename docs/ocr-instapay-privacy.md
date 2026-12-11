# OCR assist privacy (InstaPay proof review)

`supabase/functions/ocr-instapay-proof` is an admin-only helper for manual
InstaPay payment review. When enabled, it downloads one proof image from the
private `instapay-proofs` Storage bucket and uploads it to OCR.space
(`https://api.ocr.space/parse/image`) to read the transfer amount and
reference. The image is customer bank data: a transfer receipt can contain
account numbers, holder names and the transfer reference.

## Controls in the function

- **Off by default.** The third-party call runs only when the deployment sets
  the function secret `OCR_INSTAPAY_ENABLED` to exactly `true`. While the
  flag is unset (or any other value), the function returns
  `503 {"message":"ocr_disabled"}` after the admin gate and before any
  storage read or upload, so no image leaves the system. The admin UI maps
  that response to its generic localized OCR failure.
- The caller must be an authenticated admin (`profiles.is_admin` checked
  through the service-role client). The proof path is resolved from the
  `instapay_proofs` row, never from the request body.
- The OCR API key is the function secret `OCR_SPACE_API_KEY`, never in the
  app and never logged. Only extracted numbers and reference candidates are
  returned; the raw OCR text is not part of any response.
- The function never writes, approves or rejects a payment.

## Disclosure

The privacy policy copy (`privacyPolicyContent` in `l10n/app_en.arb` and
`l10n/app_ar.arb`) lists OCR.space as a processor for InstaPay receipt
reading.

## What remains

- **No image redaction.** Deterministically cropping or masking the
  account-number region is not feasible in this repo: Deno std has no image
  decoder, there is no offline OCR/imaging engine in the repository (adding
  one would be a dependency change), and receipt layouts differ per bank
  app, so a fixed crop box cannot be proven to remove account data without
  inspecting every image. The opt-in gate is therefore the enforced
  control; when an operator enables it, the full image is sent.
- OCR.space retention and regional processing are governed by OCR.space's
  own terms. Review them before enabling the flag.
- There is no separate consent dialog in the admin UI; pressing the scan
  action is the administrator's explicit request.
