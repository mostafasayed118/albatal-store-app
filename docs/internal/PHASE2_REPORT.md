# Phase 2 - Product Completeness Report

- **Date:** 2026-11-16
- **Branch:** `feat/product-completeness`
- **Base:** `192d2c3` (Phase 1 tip)
- **Scope:** analytics funnel completion, keyset catalog pagination and
  server-side search/filter, customer order cancellation and tracking.
- **Out of scope:** pushes, merges, remote Supabase commands, architecture
  refactors, dependency upgrades, the untracked performance plan.
- **Safety:** no `supabase db push`, `link`, `functions deploy`, or `--linked`
  command was executed. No secret was printed or committed. Both migrations are
  **NOT APPLIED** to any remote.

## Task status

| Task | Status | Commit | Files changed |
|---|---|---|---|
| 1. Analytics funnel | Complete | `c13dfc5` | 9 |
| 2. Catalog pagination + server search | Complete | `6b8de0e` | 30 |
| 3. Customer order lifecycle | Complete | `c269464` | 41 |
| Analytics teardown follow-up | Complete | `8760b0f` | 2 |
| Branch-coverage tests | Complete | `bf4e9de` | 9 |
| Verification | PASS | - | - |

---

## Task 1 - Analytics funnel completion

### Event contract (existing, documented before the change)

- Sink: `analytics_events(event text, properties jsonb, user_id nullable)`;
  client inserts `{event, properties}` (`migration 053`).
- `AnalyticsService` buffers up to 20 events or 10 seconds, flushes as one
  bulk insert, and swallows all sink failures. Analytics is never awaited by a
  user flow.
- Before this task only `checkout_start {order_id, items}` and
  `purchase {coupon?}` were emitted (`checkout_cubit.dart:251,303`).

### New emissions

| Event | Where | Properties | Fire rule |
|---|---|---|---|
| `product_view` | `ProductDetailsCubit._readyState` | `product_id`, `name`, `category`, `price_cents` | Once per successful details load; selection changes and rebuilds do not re-emit. |
| `add_to_cart` | `CartCubit.add` / `addSample` | `product_id`, `quantity`, `price_cents`, `sample?` | Only on a successful add; update/remove do not emit. |
| `screen_view` | `AnalyticsScreenTracker` wired once to the GoRouter delegate | `screen` (path) | Once per distinct consecutive path; refresh/rebuild duplicates are suppressed. |

### Files

- `lib/shared/services/analytics_service.dart` (screen-view constant)
- `lib/shared/services/analytics_screen_tracker.dart` (new)
- `lib/app.dart` (router listener + analytics dispose)
- `lib/features/storefront/presentation/cubit/cart_cubit.dart`
- `lib/features/storefront/presentation/cubit/product_details_cubit.dart`
- `lib/features/storefront/presentation/pages/details_page.dart`
- `lib/shared/routing/route_pages.dart`
- `test/shared/services/analytics_screen_tracker_test.dart` (new)
- `test/features/storefront/presentation/cubit/analytics_funnel_test.dart` (new)

### Tests

- Exact event names/properties for `add_to_cart` and `product_view`.
- `update` does not re-emit `add_to_cart`.
- Selection changes after a details load do not re-emit `product_view`.
- Screen tracker dedupes consecutive paths and ignores empty paths.
- Sample add carries `sample: true`.

### Owner decision

No analytics consent/opt-out setting exists in the app. Emission stays on;
the owner must decide whether a consent gate is required by the target market.

---

## Task 2 - Catalog pagination + server-side search/filter

### Ceiling and full-catalog assumptions (documented)

- Old bound: `kCatalogPageSize = 100` (`supabase_catalog_repository.dart:69`),
  applied at `fetchProducts` (`:104`); search/filter/sort ran client-side over
  that one page.
- Callers that assumed the full catalog:
  - cart hydration (`storefront_persistence.readCart` -> `findProductById`),
  - wishlist resolution (`wishlist_cubit.resolveProducts`),
  - one-tap reorder (`reorder_cubit.dart`),
  - home flash-sale product lookup (`home_page.dart`/`CatalogCubit`),
  - featured/price-bound derivations (`CatalogState`),
  - search suggestions (`catalog_page.dart`),
  - product-details full-list fallback (`product_details_cubit.dart`).
- Fixes: cart uses an async `ProductLookup` and fetches missing ids; wishlist
  and reorder fetch missing ids; the flash product is resolved by id; server
  suggestions are wired with a client fallback; home derives its views from the
  loaded pages (documented limitation below).

### Migration 083 - `catalog_page_ids`

- `supabase/migrations/083_catalog_pagination.sql` (**NOT APPLIED**).
- Keyset, never OFFSET; stable sort + id tie-breaker; limit+1 for `has_more`.
- Server-side filters: category, text query (name/description/category), price,
  color, rating, in-stock, sell-by-length, remnants, weight band, width band,
  fabric keyword.
- Sorts: featured/name (`name,id`), price asc/desc (`base_price,id`), newest
  (`created_at,id`).
- Returns ids + sort values only; the repository fetches full rows
  (variants/images) for those ids in one second query, preserving
  `ProductCodec.productSelect`.
- `SECURITY INVOKER`, `search_path=public`; products RLS stays in force.
- Partial keyset indexes + trigram name index; `search_suggestions` re-created
  idempotently so 083 works without 055.

### Repository, cubit, UI

- `CatalogPage`/`CatalogCursor` domain entities.
- `CatalogPagingRepository` capability interface (separate from
  `CatalogRepository` so legacy fakes keep compiling); extension fallbacks.
- `loadFirstPage`/`loadMore`; `hasMore`, `isLoadingMore`, `loadMoreError`,
  `nextCursor`, `suggestions`, `flashProduct` in `CatalogState`.
- Filter/sort/search changes reset the cursor; a generation token discards
  stale responses; suggestions have their own generation token.
- `CatalogPage` has a `ScrollController` prefetch (400 px), a fixed-height
  footer (spinner/Retry), lazy slivers, and no `shrinkWrap`.
- Page cache key includes every filter, sort, query, cursor and limit; only the
  unfiltered first page persists for offline.
- Pre-migration fallback: if `catalog_page_ids` is missing, the first page uses
  the legacy bounded query; `loadMore` still requires 083.

### Tests

- Repository: RPC param/cursor math, limit+1 `hasMore`, exact last page, empty,
  query cache, pre-migration fallback, empty id list, suggestions.
- Cubit: first page, append, end, filter reset, load-more error/retry, stale
  response ignored, flash product by id/failure, suggestion clearing.
- Widget: scroll triggers one more page, footer spinner, failed page keeps the
  grid and offers Retry.
- Hydration: cart outside-page id, wishlist outside-page id, reorder by id.

### Overlap with the untracked performance plan

`docs/superpowers/plans/2026-10-27-performance-bug-remediation.md` was read
only; it was not executed or modified. Overlap:

- **P0-1/T1 (app.dart cart hydration):** product lookup is now async and
  pagination-safe, but `restoreCartAfterCatalog` was not implemented; T1's
  ordering fix remains relevant.
- **P1-3/T5 (catalog_cubit/home flash poll):** `_flashStarted` prevents
  filter/search reloads from restarting the 60 s poll; the energy fix itself
  (single owner, no duplicate poll) remains.
- **T2 (metered cut length/reorder):** reorder gained a by-id fallback; the
  metered stock/reorder bug is untouched.
- **P2-2/T11 (wishlist):** resolveProducts is now async/by-id; the
  "never resolves once products is non-empty" fix is untouched.
- **P1-5 (admin order detail stale order), P1-6 (address sign-out),
  P2-3/P2-4 (recently viewed, deep links), T12:** untouched.
No change contradicts the plan; it remains a valid separate wave.

---

## Task 3 - Customer order lifecycle

### Status transitions (server source of truth)

| From | To | Actor / path |
|---|---|---|
| `pending` | `paid` | Payment callback (`paymob-callback` / COD confirm) only |
| `pending` | `cancelled` | Admin `update_order_status`; customer `cancel_order` |
| `placed` | `processing` | Admin |
| `placed` | `cancelled` | Admin; customer |
| `paid` | `processing` | Admin |
| `paid` | `cancelled` | Admin; customer (sets `refund_needed`) |
| `processing` | `shipped` | Admin |
| `processing` | `cancelled` | Admin only |
| `shipped` | `delivered` | Admin |
| `shipped` | `cancelled` | Admin only |
| `delivered` / `cancelled` / `refunded` | terminal | No transition |

Customer cancellable states: **pending, placed, paid**; never processing or
shipped. `OWNER DECISION`: confirm this default.

### Migration 084 - cancellation + tracking

- Add `carrier`, `tracking_number` (nullable, 80-char checks),
  `refund_needed` (default false), `cancelled_at`.
- `cancel_order(uuid)`: `SECURITY DEFINER`, `search_path=public, pg_temp`,
  owner check, `FOR UPDATE` + conditional `UPDATE`, stock restored once via
  `stock_restorations` and `order_items.restored`; paid sets `refund_needed`;
  returns `jsonb` codes (`cancelled`, `already_cancelled`, `not_cancellable`,
  `cancel_race`, `order_not_found`).
- `admin_set_order_tracking(uuid,text,text)`: admin check, length caps, mirrors
  `payment_id` for the existing 080 email payload.
- Tracking-change trigger sends `order_shipped` when tracking is set after the
  order is already shipped.
- RLS/grants: no new table; existing order RLS governs reads. `cancel_order`
  is granted to `authenticated` only; `admin_set_order_tracking` is
  authenticated + admin-checked.
- **NOT APPLIED** to any remote.

### Client

- `Order` gains `carrier`, `trackingNumber`, `refundNeeded`, `cancelledAt`;
  codec and repository select map them.
- `OrdersRepository.cancelOrder` -> `Result<void>`; JSON codes map to localized
  failure codes.
- `OrdersCubit.cancelOrder`: in-flight guard, no optimistic status; on success
  it quietly reloads the server list (no skeleton) so the card survives to show
  the confirmation; failure keeps the list.
- `OrderCard`: Cancel only for pending/placed/paid, confirmation dialog,
  carrier/tracking rows, copy-to-clipboard, localized success/failure.
- `AdminOrderDetailPage`: optional carrier field in the existing tracking
  dialog, refund-needed banner; admin repository calls tracking RPC before the
  status transition; `AdminOrder` maps carrier/refund.
- Notifications: cancellation uses the existing 080 trigger; tracking uses the
  084 trigger. **No Edge Function deploy required** for the tracking string
  because the 080 payload already reads the mirrored `payment_id`. A carrier in
  the email would require an Edge Function change/deploy (OWNER DECISION).

### Tests

- Repository: success, `not_cancellable`, `order_not_found`, transport failure.
- Cubit: success reload, failure keeps order, second cancellation rejected.
- Card: cancel visible/hidden, confirmation, failure copy, tracking/carrier and
  copy confirmation.
- Admin: tracking RPC before status, status-only skips tracking, projection
  selects/maps new columns.
- SQL proof scripts (static, **not executed**):
  `supabase/tests/test_083_catalog_pagination.sql`,
  `supabase/tests/test_084_customer_cancel_tracking.sql`.

---

## Verification

| Gate | Result | Evidence |
|---|---|---|
| `flutter analyze` | PASS | `No issues found!` |
| `dart format --output=none --set-exit-if-changed lib test` | PASS | `0 changed (790 files)` |
| `flutter test --coverage` | PASS | `+2196: All tests passed!` |
| Coverage >= 98.6% | PASS | `LH=14184 LF=14380 PCT=98.64%` |
| Zero-covered new files | PASS | none |
| ARB parity | PASS | `en=629 ar=629` |
| `flutter build apk --debug` | PASS | `√ Built build\app\outputs\flutter-apk\app-debug.apk` |
| Migrations in combined artifact | PASS | 083 and 084 markers present; 83 markers total |
| Code/dependency diff vs baseline | PASS | no `pubspec.yaml`/`pubspec.lock` changes |

### Migrations to apply (numeric order, owner-gated)

1. `083_catalog_pagination.sql`
2. `084_customer_order_cancel_tracking.sql`

Both are **NOT APPLIED to any remote**. 083 requires `pg_trgm`; 084 depends on
`014` (stock restoration trigger), `079` (restoration ledger lock), and `080`
(notification dispatcher). `scripts/run_all_migrations.sql` was regenerated
locally and contains both migrations.

### Commit list

```
c13dfc5 feat(analytics): complete the storefront funnel events
6b8de0e feat(catalog): keyset pagination and server-side search
8760b0f fix(analytics): cancel the flush timer on app teardown
c269464 feat(orders): add customer cancellation and tracking
bf4e9de test(coverage): cover phase 2 pagination and lifecycle branches
```

---

## OWNER DECISIONS

1. **Customer-cancellable states** — pending, placed, paid. Processing and
   shipped are excluded. Confirm; moving the boundary is a server-only change.
2. **Paid cancellation / refunds** — `refund_needed=true` is recorded, but no
   Paymob/InstaPay refund call is invented. The owner must process refunds and
   decide the provider flow. The flag is shown on the admin detail page, not in
   the admin queue.
3. **Migration application** — 083 then 084 must be reviewed and applied to
   staging, then production. No remote command was run. 084's tracking
   notification trigger requires 080 already applied.
4. **Analytics consent** — no opt-out setting exists; emission stays on until
   the owner defines a consent policy.
5. **Pagination metadata** — price slider bounds/available colors/category
   counts are derived from loaded pages; server-side filters still apply. A
   dedicated facets RPC is a possible later improvement.
6. **Carrier in notifications** — the 080 email carries the tracking string
   only. Adding the carrier requires an Edge Function change + deploy.
7. **`search_suggestions` ownership** — 083 re-creates the same function as
   proposal 055 so 083 is self-contained. Applying both is idempotent; the
   owner may prefer to keep only one source in a future cleanup.
8. **Existing test pins changed** — old tests that asserted the pre-pagination
   single-emission setters/sort, the old admin select shape, and the old
   non-reactive filter-bar harness were updated to the new contracts. The
   changes are listed in the Task 2/3 commit bodies.

---

## Residual risks / UNKNOWN

- **UNKNOWN: live database behavior.** Neither migration was executed. The SQL
  proof scripts are static and were not run against Postgres. RLS, grants,
  concurrency, and stock restoration were reviewed by source only.
- **UNKNOWN: real-device cancellation/tracking.** No device/manual flow was run.
- **Coverage:** 98.64% (14,184/14,380) — above the 98.6% gate; no zero-covered
  new file.
- **UNKNOWN: production Paymob/InstaPay refund semantics.** No provider call is
  implemented; `refund_needed` is only a flag.
- **UNKNOWN: query plan quality.** The migration is designed for the partial
  indexes, but no `EXPLAIN` was captured against a seeded database.
- **Pre-migration catalog fallback** serves the legacy first page only;
  `loadMore` fails until 083 is applied. This is deliberate fail-soft behavior.
- **Tracking format** is length-capped only; no carrier-specific validation.
- **Customer cancel after `paid`** is allowed with a refund flag. If the owner
  wants paid orders excluded, change the `IN (...)` list in `cancel_order`.

## Deviations / notes

- The PowerShell/batch deploy paths from Phase 1 were not touched.
- `scripts/run_all_migrations.sql` is generated output and was regenerated with
  the local combine script; it includes 083 and 084.
- The untracked performance plan was left untouched.
- No push, merge, or remote Supabase command was performed.
