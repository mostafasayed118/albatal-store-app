# Phase 6 — Admin Cubit Refactor (MW-4) report

**Branch:** `refactor/admin-cubits` from `chore/verification-ci` tip `f9f383f`.
**No push, no merge.** No migrations, SQL, Edge Function, pubspec, Android or
iOS changes. No remote Supabase command was executed.

## Task summary

| Task | Summary | Status |
|---|---|---|
| 0 — Inventory | Verified the audit's six pages: five real `setState` CRUD pages, plus one stale entry (`admin_instapay_reviews_page.dart` already cubit-based). Committed as `ADMIN_CUBIT_INVENTORY.md` | Done |
| 1 — Categories | `AdminCategoriesCubit` + thin page + 4 cubit tests | Done |
| 2 — Products | `AdminProductsCubit` + thin page + 4 cubit tests | Done |
| 3 — Image manager | `AdminImagesCubit` (data, upload flow, serialized mutations, double-upload guard) + thin page + 10 cubit tests | Done |
| 4 — Variant editor | `AdminVariantsCubit` (list + upsert + double-submit guard) + thin page + 6 cubit tests | Done |
| 5 — Product edit | `AdminProductEditCubit` (categories preselect/degraded fallback, single-row prefill, upsert) + thin page + 10 cubit tests | Done |
| Final — Guardrail | `test/architecture/presentation_pages_no_data_test.dart` with explicit shrinking allowlist | Done |

## Inventory before/after

| Page | `setState` before → after | Data logic removed | Cubit added | Cubit tests |
|---|---|---|---|---|
| `admin_categories_page.dart` | 3 → 0 | `getAllCategories`, loading/error/empty | `AdminCategoriesCubit` (75 L) | 4 |
| `admin_products_page.dart` | 3 → 0 | `getAllProducts`, refresh-after-pop | `AdminProductsCubit` (75 L) | 4 |
| `admin_image_manager_page.dart` | 7 → 0 | paths load, upload flow, serialized mutation queue, persist | `AdminImagesCubit` (237 L) | 10 |
| `admin_product_edit_page.dart` | 9 → 2 | category preselect/degraded fallback, prefill, upsert | `AdminProductEditCubit` (144 L) | 10 |
| `admin_variant_editor_page.dart` | 3 → 0 | variant list, upsert, double-submit guard | `AdminVariantsCubit` (107 L) | 6 |

The two remaining `setState` calls in the product-edit page are the purely
ephemeral `sellByLength` and `isActive` switches, which the brief explicitly
permits to stay local. No repository call remains inside any `State`.

## Files changed

17 files, +1,957 / −496 lines:

- Inventory doc: `docs/internal/ADMIN_CUBIT_INVENTORY.md`
- 5 cubits: `lib/features/admin/presentation/cubit/admin_{categories,products,images,variants,product_edit}_cubit.dart`
- 5 thin pages: `lib/features/admin/presentation/pages/admin_{categories,products,image_manager,variant_editor,product_edit}_page.dart`
- 5 cubit test files + 1 architecture guardrail under `test/`

No `lib/` file outside `features/admin/presentation/` was touched.

## FOUND-BUG

None found in the original pages. One behavior detail was deliberately
**preserved**, not "fixed": the image manager's serialized mutation queue
caught thrown repository calls and showed a generic `adminImageUploadFailed`
message. The first cubit draft let the throw escape; an existing branch test
caught it, and the cubit now reproduces the generic-message behavior.

## Architecture guardrail

`test/architecture/presentation_pages_no_data_test.dart` scans every
`lib/features/**/presentation/pages/*.dart` for:
- imports containing `/data/`,
- `getIt<`,
- direct repository method calls (`somethingRepository.method(`).

Explicit `KNOWN-VIOLATION` allowlist (expected to shrink):

| File | Reason |
|---|---|
| `admin_catalog_page.dart` | guarded navigation calls `repository.isCurrentUserAdmin()` — read-only access check, no CRUD state |
| `admin_image_upload_flow.dart` | pure context-free helper calls `repository.adminSetProductImages`; invoked by `AdminImagesCubit`, not a widget State |
| `support_page.dart` | pre-existing `StatelessWidget` calls `supportRepository.getChannels()` inline; outside MW-4 admin scope |

A second test asserts no stale allowlist entries. The guard passes on the
final tree.

## OWNER DECISION

- The existing admin cubits define state **in the same file** as the cubit
  (`admin_coupons_cubit.dart`, `admin_customers_cubit.dart`) with a `Status`
  enum + `Equatable` + `copyWith`. The brief also named `<feature>_state.dart`;
  creating separate files would invent a style the repo does not use. Followed
  the repo's single-file status-enum style.
- Cubits that need to signal a one-shot snackbar (images) use an `id`-bearing
  action field, mirroring the existing `AdminInstapayCubit.lastAction` pattern.

## Verification commands & results

| Gate | Command | Result |
|---|---|---|
| Analyze | `flutter analyze --no-pub` | **PASS** — No issues found (79.0 s) |
| Format | `dart format --output=none --set-exit-if-changed lib test` | **PASS** — 829 files, 0 changed |
| Unit + widget | `flutter test --coverage` | **PASS** — `+2352: All tests passed!` (7:36), up from 2,316 in Phase 5 (+36 new tests) |
| Coverage | `coverage/lcov.info` LF/LH | **PASS** — 98.6379% (LH 14,556 / LF 14,757) ≥ 98.6% |
| ARB parity | `python scripts/check_ci_consistency.py` | **PASS** — en 632 / ar 632 |
| Migration consistency | same script | **PASS** — 84 migrations, artifact fresh |
| Integration flows | `flutter test integration_test/<flow>.dart -d windows` (one process each) | **PASS** — all five: browse 77.3 s · cart 67.6 s · order 70.3 s · auth 67.0 s · locale 77.3 s; each `+1: All tests passed!` |
| Debug APK | `flutter build apk --debug` | **PASS** — `app-debug.apk` built (198,280,553 bytes, 46.5 s) |
| Diff scope | `git diff --name-only f9f383f..HEAD -- supabase/ pubspec.* android/ ios/` | **PASS** — empty; no forbidden-path changes |

## Migration state

No migrations added. Migrations **083**, **084**, **085** remain
**NOT APPLIED**.

## Residual risks / UNKNOWN

- **Push / GitHub runs** — UNKNOWN: not pushed. The repo is currently
  **PUBLIC** on GitHub, contrary to the owner's expectation that it is private
  until Phase 8. Push is on hold pending owner action.
- **iOS build / integration workflow** — UNKNOWN: written in Phase 5, never
  executed on GitHub; first run is the first proof.
- **Staging smoke** — UNKNOWN: owner-only, third consecutive report without
  a result.
- **Real device** — UNKNOWN: no device run in this phase.
