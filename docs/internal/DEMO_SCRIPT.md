# Demo video / GIF script — DRAFT ONLY

**Status: DRAFT.** Nothing has been recorded, rendered, or generated. No video
or GIF was produced in Phase 9. Shots are mapped to real screens; where a real
render is not available, it is marked `UNKNOWN — needs capture`.

Total target: 78 seconds. Narration: English. Arabic captions: burn in an
Arabic translation of each narration line; do not generate or translate via an
image model. Use the app's own localized strings where a screen is shown.

| # | Time | Shot (real screen) | On-screen text | Narration (English) |
|---|---|---|---|---|
| 1 | 0–5s | Cold start → home (English, light) | "Al Batal Elite" | "A fabric-commerce app built for both storefront and back office." |
| 2 | 5–12s | Catalog with loaded page + filter chips | "Catalog · filters · facets" | "Server-side pagination, filters and facets keep large catalogs fast." |
| 3 | 12–19s | Product details with metered cut controls | "Metered cuts · live stock" | "Product details carry variants, cut length and live stock." |
| 4 | 19–26s | Search with suggestions | "Search · suggestions" | "Search is debounced, with recent queries and server suggestions." |
| 5 | 26–34s | Cart with quantity stepper | "Cart · coupons" | "Cart works offline first; the server owns the final price." |
| 6 | 34–43s | Checkout summary → payment method | "Checkout · COD / Paymob / InstaPay" | "Checkout offers cash on delivery, a hosted card flow, and InstaPay proof review." |
| 7 | 43–50s | Order success | "Order placed" | "A server-created order closes the loop." |
| 8 | 50–58s | Orders list with shipped tracking | "Carrier · tracking · cancel" | "Customers can cancel eligible orders and copy shipment tracking." |
| 9 | 58–66s | Settings with Arabic locale + dark theme | "English / العربية · light / dark" | "Arabic RTL and two themes are first-class, not an afterthought." |
| 10 | 66–74s | Admin dashboard → orders | "Admin · same architecture" | "The admin surface uses the same Cubit architecture, not widget-local logic." |
| 11 | 74–78s | Logo end-card | "MIT · 2,352 tests · 98.66% coverage" | "Open source, with evidence behind the claims." |

## Capture notes

- Use the real running app (desktop or emulator), never generated imagery.
- Form factor: phone 390×844; if a tablet render is available, use it for shot 10.
- `UNKNOWN — needs capture` for shots 6, 8 and 10 if the corresponding real
  renders are not obtainable in Phase 9 Task 3.
- Do not present Windows golden PNGs as app screenshots; goldens are Linux-only.
- End-card numbers must match `docs/internal/PHASE8_REPORT.md` at recording time.

## Arabic captions

Each narration line gets a short Arabic caption burned in below the safe area;
use the app's own `AppLocalizations` strings for UI text where applicable so the
caption and the on-screen copy do not disagree.
