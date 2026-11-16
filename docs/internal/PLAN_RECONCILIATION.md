# Plan Reconciliation — Performance & Bug Remediation

- **Plan:** `docs/superpowers/plans/2026-10-27-performance-bug-remediation.md`
  (read-only; not modified, not executed as a whole)
- **Reconciled against:** `feat/correctness-and-facets` from
  `73956ce` (Phase 2 tip)
- **Method:** every task was re-read against the CURRENT code. Where a task
  looked valid, a failing regression test was written before the fix (red
  then green). The plan's line numbers are stale and are not trusted.
- **Scope of execution:** CORRECTNESS tasks only. PERFORMANCE tasks that need
  a DevTools frame/memory trace or an Android battery/netstats run, PACKAGING,
  and the T16 owner decisions are `DEFERRED` — no device profile was run.

Status legend: **STILL-VALID** · **ALREADY-FIXED-BY-PHASE-2** ·
**INVALID/CHANGED** · **DEFERRED-BY-DESIGN**. Class: **CORRECTNESS** ·
**PERFORMANCE** · **PACKAGING** · **PROCESS**.

| Task | Status | Class | Evidence (current HEAD) | Decision / commit |
|---|---|---|---|---|
| T0 — start gate / baseline | INVALID/CHANGED | PROCESS | Branch is Phase 2 tip `73956ce`; baseline is 2,196 tests / 98.64%, not the plan's 2,129 / 98.63% / `529ef94`. | Not re-run as written. Phase 3 branch created from the real tip; new baseline recorded in `PHASE3_REPORT.md`. |
| T1 — cart hydration ordering | STILL-VALID (partially mitigated) | CORRECTNESS | `app.dart:119-128` called `CartCubit.restore()` before `CatalogCubit.load()`; Phase 2's async by-id lookup (`app.dart:95-100`) avoided a total drop but caused one network fetch per line and still lost lines offline. | **FIXED** `853961b`: `cart_hydration.dart` waits for the catalog (15 s timeout, always restores); Restore tests red→green. |
| T1 — session PII reset (P1-6) | STILL-VALID | CORRECTNESS | `addresses_cubit.dart` had no `clear()`; `orders_cubit.dart` had none; the auth listener (`app.dart:186`) only mirrored tier/push, so the encrypted wipe left the previous user's addresses/orders visible in memory. | **FIXED** `853961b`: both `clear()` methods + auth-transition reset; app-level test seeds one address and asserts empty after sign-out. |
| T1/P2-7 — image cache clear on sign-out | STILL-VALID | CORRECTNESS (privacy/memory) | No `imageCache.clear()` on sign-out in `lib/app.dart`. | **FIXED** `853961b`: clears + `clearLiveImages()` on sign-out/account switch (not guest→auth). |
| T2 — metered stock / reorder (P0-2) | STILL-VALID | CORRECTNESS | `product.dart:143` only had `stockFor(color,length)`; `product_details_cubit.dart:42` and `reorder_cubit.dart:67` used it, so a `2.5` cut looked up `Gold-2.5` (absent) and disabled the CTA. | **FIXED** `1d75fe5`: `availableCuts` + `meteredBaselineSize` (prefers the server-required `1m`); entity/details/reorder tests red→green. |
| T3 — admin stale order detail (P1-5) | STILL-VALID | CORRECTNESS | `admin_cubit.dart` `loadOrderDetails` never cleared `selectedOrder`; the page rendered any non-null order, so a failed/not-found load kept A's details for B. | **FIXED** `5e6a936`: clear at load start and on null/failure; page renders only `order.id == widget.orderId`; cubit + page tests red→green. |
| T4 — connectivity periodic probes (P0-3) | STILL-VALID | PERFORMANCE | `connectivity_gate.dart` still subscribes to the package status stream; the saving is measured in requests/battery. | **DEFERRED**: needs device energy/netstats evidence (T15 profile), not a source-only claim. |
| T5 — flash poll ownership / duplicate startup fetch (P1-3) | STILL-VALID | CORRECTNESS (lifecycle) | `home_page.dart:49-57` still started its own `loadFlashSales()` on mount while `CatalogCubit.load()` started one; concurrent loads each issued a request. | **FIXED** `857475b`: single-flight `loadFlashSales`; HomePage no longer fetches. Tests pin one startup request and joined concurrent calls. |
| T5 — 60 s → 5 min interval + stop-when-empty | STILL-VALID | PERFORMANCE | `flashPollInterval = 60s`; the poll runs while the app is foregrounded. | **DEFERRED**: energy change; must be measured with the T15 device profile. |
| T6 — payment fallback polling / InstaPay resume (P1-4) | STILL-VALID | PERFORMANCE | `payment_status_watcher.dart` still uses the 45 s fallback cadence; no backoff/poll bound was added. | **DEFERRED**: device timing/energy evidence required; risk of changing payment recovery without a live staging order. |
| T7 — pause timers while backgrounded (P2-9) | STILL-VALID | PERFORMANCE | No `WidgetsBindingObserver` / lifecycle pause in `lib/app.dart`. | **DEFERRED**: energy proof needs the T15 background battery run. |
| T8 — splash remote-config block (P1-1) | STILL-VALID | PERFORMANCE | `splash_page.dart` still awaits config up to 2 s and delays navigation 350 ms. | **DEFERRED**: startup trace required; the T12A location guard touched this file for correctness only. |
| T9 — image/proof bounds, signed URLs, global cache (P1-2/P2-8) | STILL-VALID | PERFORMANCE (memory/network) | Full-size proof thumbnails and per-render signed URLs remain; no `image_cache_config.dart`. | **DEFERRED**: memory/network proof needs the T15 profile. |
| T10 — packaging / assets / tree-shaking (P1-7) | STILL-VALID | PACKAGING | Release workflow still bypasses icon tree-shaking and publishes a universal APK. | **DEFERRED BY DESIGN**: owner-gated CI/assets/pubspec changes; no GO in this phase. |
| T11A — wishlist removals never reach the server (P2-1) | STILL-VALID | CORRECTNESS | `WishlistRepository.writeWishlist(ids)` had no removal channel; `SupabaseWishlistRepository` only called the union `sync_wishlist` RPC, so a removed id came back on the next read. | **FIXED** `cca5990`: `WishlistRemovalRepository` capability, `removeWishlist` delete before the union sync, removed set computed in the cubit. Repository/cubit tests red→green. |
| T11B — new wishlist ids never resolve (P2-2) | STILL-VALID | CORRECTNESS | `wishlist_page.dart:55` guarded `_tryResolve` on `products.isEmpty`; once one product resolved, a newly saved id never appeared. `resolveProducts` also emitted unconditionally. | **FIXED** `cca5990`: resolve whenever ids exist + `listEquals` no-churn; page test saves a second id and expects both. |
| T11C — recently viewed strip never updates in-session (P2-3) | STILL-VALID | CORRECTNESS | Details wrote to `RecentlyViewedStore` only; the home strip listens to the app-scoped `RecentlyViewedCubit`, which never saw the write. | **FIXED** `cca5990`: `onViewed` callback wired to the cubit via the route builder (registered in GetIt by `app.dart`); cubit + DetailsPage tests. |
| T12A — deep links discarded by splash (P2-4) | STILL-VALID | CORRECTNESS | `_handleDeepLink` used `push`; the splash's delayed `go(home)` replaced the stack. The plan's assumption that `go` alone disposes the splash is wrong — the splash stays mounted through the route transition, reproduced by the failing app test. | **FIXED** `95db84c`: deep links use `go`, AND `splash_page.dart:88` only navigates while the current location is still `/splash`. App-level red→green test. |
| T12B — checkout resume CTA (P2-5) | STILL-VALID | CORRECTNESS | `checkout_page.dart` kept the ordinary "Proceed to Payment" CTA while `placing` with a pending order; tapping it could create another pending order and there was no way back to payment. | **FIXED** `95db84c`: `_openPayment` is shared and the CTA becomes `Complete Payment`, which reopens the existing pending order; no second order is created. Widget test red→green. |
| T13 — admin dashboard coalescing (P2-6) | STILL-VALID | PERFORMANCE | Dashboard still serializes loads and re-checks admin per tile. | **DEFERRED**: performance-only; no user-visible correctness claim, no profile run. |
| T14 — micro-jank rebuild scopes (P3-1) | STILL-VALID | PERFORMANCE | Formatter allocations/rebuild scopes unchanged. | **DEFERRED**: authoritative proof is a DevTools frame trace (T15). |
| T15 — final proof / device profile | DEFERRED-BY-DESIGN | PROCESS | Needs the owner's phone, DevTools, batterystats and release signing. | **DEFERRED**: Phase 3 runs its own analyze/test/format/APK gates; no device claims. |
| T16 — deferred owner items | DEFERRED-BY-DESIGN | PROCESS | Image derivatives, pending-order store, iOS release, brand/font conversion, bootstrap shell. | **DEFERRED**: require explicit owner GO. |
| P1-1/P1-2/P1-4/P1-7 | STILL-VALID | PERFORMANCE/PACKAGING | Same files as T8/T9/T6/T10. | Covered by those DEFERRED rows. |

## Deliberate deviations from the plan

1. **T11A capability instead of changing `WishlistRepository.writeWishlist`.**
   The plan asks for an optional `removed` parameter on the interface, which
   would force edits in 17 test fakes. A separate
   `WishlistRemovalRepository` capability preserves every existing fake and
   keeps the removal contract explicit; the Supabase decorator is the only
   producer that needs it.
2. **T2 baseline selection.** The plan takes the first size ending in `m`;
   the server (migration 077) requires the `1m` variant, so the
   implementation prefers `1m` and only falls back to the first meter size
   for legacy data.
3. **T12A extra splash guard.** Changing `push` to `go` was not sufficient:
   the splash remains mounted during the route transition and its delayed
   `go(home)` still fired. The failing test exposed this; the location guard
   is the minimal fix.
4. **T3 no `dispose` clear.** The plan suggested clearing the selected order
   in the page's `dispose`; reading a provider in `dispose` risks a
   use-after-dispose. The cubit clears at load start and the page checks the
   id, which closes the same hole without lifecycle risk.
5. **No PERFORMANCE execution.** T4/T5-interval/T6/T7/T8/T9/T13/T14 are
   recorded as DEFERRED with the evidence each one still needs; none was
   claimed as fixed.

## Verification of the executed fixes

Each fix has a regression test that was run red before the change and green
after it:

- `cart_hydration_test.dart`, `addresses_clear_test.dart`,
  `orders_clear_test.dart`, `app_bootstrap_branches_test.dart` (T1)
- `product_metered_stock_test.dart`,
  `product_details_metered_stock_test.dart`, `reorder_cubit_test.dart` (T2)
- `admin_cubit_test.dart`, `admin_order_detail_stale_test.dart` (T3)
- `catalog_flash_poll_test.dart`, `catalog_flash_sale_test.dart` (T5 ownership)
- `supabase_wishlist_repository_test.dart`, `wishlist_cubit_branches_test.dart`,
  `wishlist_resolution_test.dart`,
  `details_records_recently_viewed_test.dart`,
  `details_recently_viewed_cubit_test.dart` (T11)
- `app_bootstrap_branches_test.dart` (deep link), `checkout_resume_test.dart` (T12)
