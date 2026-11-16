# Phase 3 — Correctness, Facets, and Analytics Opt-out

- **Date:** 2026-11-16
- **Branch:** `feat/correctness-and-facets`
- **Base:** `73956ce` (Phase 2 tip, `feat/product-completeness`)
- **Scope:** reconcile the untracked performance/bug plan against the Phase 2
  HEAD, execute the still-valid correctness fixes, add server-side catalog
  facets, and add a persisted analytics opt-out.
- **Safety:** no `supabase db push`, `link`, `functions deploy`, or `--linked`
  command was executed; no secret was printed or committed. All migrations are
  local SQL files and **NOT APPLIED** to any remote.
- **Staging smoke:** **NOT PERFORMED by the agent.** The Phase 3 hard rule
  forbids remote Supabase commands, and no `STAGING_PROJECT_REF` was provided
  in this workspace. The owner-run steps are listed below.

## Task status

| Task | Status | Commits |
|---|---|---|
| 1. Plan reconciliation + correctness fixes | Complete | `853961b`, `1d75fe5`, `5e6a936`, `857475b`, `cca5990`, `95db84c`, `8abc456` |
| 2. Catalog facets RPC + client | Complete | `9bf353f` |
| 3. Analytics opt-out | Complete | `037b294` |
| Verification tests | Complete | `d88f92e` |
| Verification | PASS | - |

---

## Task 1 — Reconciliation and correctness

The full table is in [`PLAN_RECONCILIATION.md`](PLAN_RECONCILIATION.md). It
re-checks every T0–T16 task against the current code and records the class
(CORRECTNESS / PERFORMANCE / PACKAGING / PROCESS), the evidence, and the
decision. The plan file itself was not modified.

Executed correctness tasks (each with a regression test that was red before
the fix and green after):

1. **T1 cart hydration + session reset** (`853961b`)
   - `lib/features/storefront/presentation/cubit/cart_hydration.dart` waits
     for `CatalogCubit.load()` (15 s timeout, always restores) so persisted
     cart lines resolve from the warm catalog cache instead of one network
     fetch per line.
   - `AddressesCubit.clear()` / `OrdersCubit.clear()` and the auth listener
     (`lib/app.dart:186-200`) drop the previous user's in-memory state and
     image cache on sign-out / account switch; guest→auth keeps device-level
     guest addresses.
2. **T2 metered stock** (`1d75fe5`)
   - `Product.availableCuts` / `meteredBaselineSize`
     (`lib/core/entities/product.dart:143+`); the details CTA and reorder now
     divide the `1m` baseline stock by the selected cut.
3. **T3 admin stale detail** (`5e6a936`)
   - `AdminCubit.loadOrderDetails` clears `selectedOrder` at load start and
     on not-found/failure; `AdminOrderDetailPage` renders only when
     `selectedOrder.id == widget.orderId`.
4. **T5 flash-fetch ownership** (`857475b`)
   - `CatalogCubit.loadFlashSales` is single-flight; `HomePage` no longer
     starts a second fetch on mount. The 60 s interval / background pause are
     PERFORMANCE and remain deferred.
5. **T11 wishlist/recently viewed** (`cca5990`)
   - Server-side removal deletes before the union sync
     (`WishlistRemovalRepository` capability; existing owner DELETE RLS).
   - Wishlist resolution runs whenever ids exist and is no-churn with
     `listEquals`.
   - `ProductDetailsCubit.onViewed` is wired to the app-scoped
     `RecentlyViewedCubit`, so the home strip updates in-session.
6. **T12 deep links + checkout resume** (`95db84c`)
   - Deep links use `go`, and `SplashPage` only navigates while the current
     location is still `/splash` (the page stays mounted through the
     transition, so `go` alone was not enough — proven by the failing test).
   - When an order is pending, the checkout CTA becomes `Complete Payment`
     and reopens that order instead of creating a second one.

Deferred by class (no device profile was run, so no performance claim is
made): T4 connectivity probes, T5 interval, T6 payment fallback, T7
background timers, T8 splash config wait, T9 image/proof bounds, T13 dashboard
coalescing, T14 micro-jank, T10 packaging, T15 final device proof, T16 owner
items. Each deferral and the evidence it still needs is in the reconciliation
table.

---

## Task 2 — Catalog facets RPC

### Migration 085 — `catalog_facets`

`supabase/migrations/085_catalog_facets.sql` (**NOT APPLIED**):

- `catalog_filtered_products(...)` is now the single filter predicate
  (category, text, price, colour, rating, stock, sell-by-length, remnants,
  weight, width, fabric keyword). `catalog_page_ids` is re-created on top of
  it with the same signature/return shape/cursor rules from 083, so a page
  and its facets cannot disagree.
- `catalog_facets(...)` returns one `jsonb`:
  - `total` — every filter applied;
  - `price_min` / `price_max` — price facet excluded;
  - `colors` — distinct active variant colours with stock > 0, colour facet
    excluded;
  - `categories` — per-category counts, category facet excluded.
- `SECURITY INVOKER`, `search_path = public`; products RLS stays in force.
- One new partial index (`idx_products_active_category_id`) justified in the
  file for the category grouping; min/max price and colour reuse the 083
  indexes.
- Static proof: `supabase/tests/test_085_catalog_facets.sql`.
  **UNKNOWN: not executed against a database.**

### Client

- `CatalogFacets` domain entity with value equality over the collections.
- `CatalogFacetsRepository` capability (separate from
  `CatalogPagingRepository`; documented deviation — adding a method to the
  paging interface would break every existing implementer, whereas the
  capability keeps legacy fakes compiling).
- `SupabaseCatalogRepository.fetchCatalogFacets` sends the same 12 filter
  params, parses the jsonb, caches by the full filter signature for the
  existing 5-minute TTL, and returns `Failure` when 085 is absent.
- `CatalogState.facets`; `catalogPriceMin/Max`, `availableColors` and
  `categoryProductCount` prefer facets and fall back to the loaded pages when
  facets are null (pre-085 / offline).
- `CatalogCubit` refreshes facets after every first page, with its own
  generation token (stale responses ignored); filters clear facets
  immediately so another filter's bounds never drive the slider.
- The filter sheet (price slider + colour chips) and the categories page bind
  automatically through those state getters.

### Tests

- Repository: param mapping, jsonb parsing, filter-signature cache, missing
  RPC.
- Cubit: emit, stale-response discard, failure clears without erroring.
- State: facet precedence vs page fallback.
- Widget: the filter sheet's slider bounds come from facets (100–900) rather
  than the single loaded product (500).

---

## Task 3 — Analytics opt-out

- `AppSettings.analyticsEnabled` defaults ON (OWNER DECISION);
  `LocalSettingsRepository` persists it under `analytics_enabled` and reads a
  missing key as ON.
- `AnalyticsService.setEnabled(bool)`: OFF drops every later event, cancels
  the flush timer and discards the unsent buffer (no post-consent upload);
  ON resumes. A flush already in flight cannot be recalled.
- `SettingsCubit` applies the persisted value on load and `toggleAnalytics`
  switches the service before persisting; a failed write reverts both the
  service and the switch.
- `AnalyticsToggleTile` is on the settings page with EN/AR copy and a one-line
  explanation. Crash reporting (Sentry) was not touched; see OWNER DECISION 4.
- Persistence uses an `AnalyticsPreferenceRepository` capability so existing
  `SettingsRepository` fakes keep compiling.

### Tests

- Service: disabled drops events; opt-out clears the buffer; re-enable
  resumes.
- Local repository: default ON and opt-out survives a fresh repository
  (restart).
- Cubit: load applies persisted OFF; toggle persists and drops the buffer;
  failed persist reverts the service.
- Widget: the settings toggle reflects ON and persists OFF.

---

## Verification

| Gate | Result | Evidence |
|---|---|---|
| `flutter analyze` | PASS | `No issues found!` |
| `dart format --output=none --set-exit-if-changed lib test` | PASS | `0 changed (809 files)` |
| `flutter test --coverage` | PASS | `+2249: All tests passed!` |
| Coverage >= 98.6% | PASS | `LH=14392 LF=14585 PCT=98.68%` |
| ARB parity | PASS | `en=631 ar=631` |
| `flutter build apk --debug` | PASS | `√ Built build\app\outputs\flutter-apk\app-debug.apk` |
| Migrations in combined artifact | PASS | 083, 084, 085 markers present; 84 markers total |

## Migrations (ordered, all **NOT APPLIED**)

1. `083_catalog_pagination.sql` (Phase 2)
2. `084_customer_order_cancel_tracking.sql` (Phase 2)
3. `085_catalog_facets.sql` (Phase 3; depends on 083, which it re-creates)

`scripts/run_all_migrations.sql` was regenerated locally and contains all
three. 085 must be applied after 083. 084 depends on 014/079/080.

### Owner-run staging gate (not executed by the agent)

The Phase 3 hard rule forbids remote Supabase commands, so the owner must:

1. Set `STAGING_PROJECT_REF` and run `scripts/deploy-staging.ps1` (dry-run by
   default); confirm it lists only 083/084/085, then run with `-Confirm`.
2. Run `supabase/tests/test_083_catalog_pagination.sql`,
   `test_084_customer_cancel_tracking.sql`, `test_085_catalog_facets.sql` in
   the staging SQL editor.
3. Smoke: catalog scroll + filter/search, cancel an order, admin tracking
   visible to the customer.
4. If any step fails, send the error; Phase 3 SQL is intentionally unverified
   live and may need a fix before Phase 4.

## OWNER DECISIONS

1. **Analytics default ON.** Implemented with a persisted toggle. The owner
   approved the toggle in the Phase 3 kickoff; confirm the default for the
   target market.
2. **Crash reporting has no toggle.** Sentry was untouched in this task. It
   collects diagnostics rather than usage analytics, but a separate privacy
   decision is still required if the store policy asks for one.
3. **Analytics opt-out clears the unsent buffer without uploading it.**
   Safest privacy interpretation of "flush and clear"; an in-flight flush can
   still complete.
4. **Customer-cancellable states remain `pending` / `placed` / `paid`**
   (owner approved in the kickoff). `refund_needed` remains a manual flag; no
   Paymob/InstaPay refund integration was added.
5. **Migration application is owner-gated.** 083/084/085 are unapplied; the
   staging smoke above is the owner's step, and the agent did not run it.
6. **Carrier in the notification email is deferred** (owner approved); the
   080 payload still carries only the tracking string.
7. **`search_suggestions` remains re-created by 083** (idempotent; owner
   approved keeping it).
8. **Changed test pins** remain justified in the Phase 2 commit bodies; this
   phase only added tests.
9. **T10 packaging and all device-profile tasks are deferred**; no release
   size, battery, memory or frame-time claim is made.

## Residual risks / UNKNOWN

- **UNKNOWN: live database behavior.** None of 083/084/085 or the proof
  scripts was executed. RLS, grants, the shared helper refactor, the facet
  CTE plans and the facet/page agreement are source-reviewed only.
- **UNKNOWN: staging smoke and deploy.** Not performed by the agent; see the
  owner-run steps. No remote command was run.
- **UNKNOWN: facet performance on a large catalog.** `catalog_facets` calls
  the helper four times in one statement; no `EXPLAIN` was captured. The
  category index is justified, but a large-catalog plan review is pending.
- **UNKNOWN: analytics opt-out timing at cold start.** Settings load applies
  the persisted value as soon as prefs are read; an event batch completed
  before that read could in theory flush. The buffer is cleared at opt-in
  application, and the 10 s/20-event thresholds make this window small.
- **UNKNOWN: wishlist delete against live PostgREST.** `.inFilter` is already
  used by the catalog repository and compiles; the owner DELETE policy was not
  exercised live.
- **UNKNOWN: deep-link behavior on every platform.** The splash race is
  covered by an app-level test; iOS universal-link delivery and OAuth
  hand-off were not device-tested.
- **DEFERRED:** T4, T5-interval, T6–T10, T13–T16 as listed in the
  reconciliation table. No performance or packaging claim is made for them.
- **Field refactor risk:** 085 re-creates `catalog_page_ids`; the static proof
  checks the return shape and the shared helper, but only a live apply can
  prove the query plans.

## Files changed (summary)

- Task 1: `lib/app.dart`,
  `lib/features/storefront/presentation/cubit/{cart_hydration,catalog_cubit,
  orders_cubit,product_details_cubit,reorder_cubit,wishlist_cubit}.dart`,
  `lib/features/addresses/presentation/cubit/addresses_cubit.dart`,
  `lib/features/admin/presentation/{cubit/admin_cubit,pages/admin_order_detail_page}.dart`,
  `lib/features/storefront/domain/repositories/{wishlist_repository,
  wishlist_sync_remote}.dart`,
  `lib/features/storefront/data/{supabase_wishlist_repository,
  supabase_wishlist_sync_remote}.dart`,
  `lib/features/storefront/presentation/pages/{wishlist_page,details_page,
  checkout_page}.dart`, `lib/features/onboarding/presentation/pages/splash_page.dart`,
  `lib/shared/routing/route_pages.dart`,
  `lib/core/entities/product.dart`, plus the regression tests named in the
  reconciliation file.
- Task 2: `supabase/migrations/085_catalog_facets.sql`,
  `supabase/tests/test_085_catalog_facets.sql`,
  `lib/features/storefront/domain/entities/catalog_facets.dart`,
  `lib/features/storefront/domain/repositories/catalog_repository.dart`,
  `lib/features/storefront/data/supabase_catalog_repository.dart`,
  `lib/features/storefront/presentation/cubit/{catalog_cubit,catalog_state}.dart`,
  `lib/features/storefront/presentation/widgets/home/home_helpers.dart`, tests.
- Task 3: `lib/shared/services/analytics_service.dart`,
  `lib/features/settings/{domain/repositories/settings_repository,
  data/local_settings_repository,presentation/cubit/settings_cubit,
  presentation/cubit/settings_state,presentation/pages/settings_page,
  presentation/widgets/settings/analytics_toggle_tile}.dart`, `lib/app.dart`,
  ARB + generated l10n, tests.
- Docs: `docs/internal/PLAN_RECONCILIATION.md`,
  `docs/internal/PHASE3_REPORT.md`.
- `scripts/run_all_migrations.sql` regenerated with 085.
