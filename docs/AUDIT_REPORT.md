# Al Batal Elite — Independent Technical Audit

| | |
|---|---|
| **Audit date** | 2026-11-15 |
| **Repository** | `C:\flutter_projects\albatal_store` |
| **Branch / HEAD** | `master` @ `084ea30` |
| **Working tree at start** | Clean except one pre-existing untracked plan: `docs/superpowers/plans/2026-10-27-performance-bug-remediation.md` (not touched) |
| **Toolchain** | Flutter 3.47.5 stable · Dart 3.13.4 · Windows 11 25H2 · Android SDK 37 / JDK 21 |
| **Method** | Read-only source inspection, first-party gate runs, static scans, pub.dev registry checks. This report is the only file created. |
| **Exclusions** | `build/`, `.dart_tool/`, `.trees/`, `node_modules/`, generated l10n except where noted |

> **Evidence rule:** every finding below cites a path with line numbers, a command output, or a measured count. Items that could not be verified are marked **UNKNOWN** with the check that was attempted.

---

## 1. Executive Summary

**Overall health: 8.5 / 10.** This is a genuinely production-grade Flutter codebase, not a demo: analyzer is clean under the project's lint set, 2,138 tests pass with 98.65% line coverage, the Supabase backend has RLS on all 25 tables, Paymob callbacks are HMAC-verified fail-closed, and the UI is a real token-driven design system with Arabic/English parity. The remaining risk is concentrated in **release/presentation**, not engineering: an iOS bundle id still says `com.example.*`, the App Store privacy manifest is missing, a tracked Supabase config points at **production** while labelled staging, two owner credential rotations are still open, and the README's public numbers are months stale. Fixing the six High findings would move this to a credible 9.3+ portfolio flagship.

| Dimension | Weight | Score | Basis |
|---|---:|---:|---|
| Architecture & maintainability | 20% | 8.5 | Feature-first Clean Architecture, zero presentation→data imports, GetIt isolated to composition root; admin CRUD pages bypass cubits |
| Code quality & performance | 20% | 9.0 | `flutter analyze` clean, 0 TODO/FIXME/HACK, 0 empty catches, cached/memoized catalog, lazy lists; 8 build methods >150 lines |
| Security & data protection | 20% | 8.5 | RLS 25/25 tables, encrypted session/PII, HMAC fail-closed, CI secret scan; open key rotations + prod-pointing config |
| Testing & CI | 15% | 9.0 | 2,138/2,138 tests, 98.65% coverage, 7 CI jobs + release workflow; no `integration_test`, no iOS CI |
| Feature completeness | 15% | 8.0 | Catalog/cart/checkout/payments/orders/admin complete; no customer cancel, no pagination, analytics 2/4 |
| UX & portfolio readiness | 10% | 7.5 | Strong design system/RTL/responsive core; 2 screenshots, stale README, internal docs at repo root |
| **Weighted overall** | **100%** | **8.50** | `0.20×8.5 + 0.20×9.0 + 0.20×8.5 + 0.15×9.0 + 0.15×8.0 + 0.10×7.5 = 8.50` |

**Finding counts:** 0 Critical · 6 High · 12 Medium · 8 Low.

---

## 2. Project Identity & Environment

| Item | Value | Evidence |
|---|---|---|
| App name | `al_batal_elite` (display: Al Batal Elite) | `pubspec.yaml:1`, `lib/app.dart:306` |
| Description | "Premium fabric commerce foundation for Al Batal Elite." | `pubspec.yaml:2` |
| Version | `0.1.0+1` | `pubspec.yaml:4` |
| Android application id | `com.albatal.elite` | `android/app/build.gradle.kts:42,55` |
| iOS bundle id | **`com.example.albatalStore`** (placeholder) | `ios/Runner.xcodeproj/project.pbxproj:385` |
| Dart / Flutter constraints | Dart `>=3.3.0 <4.0.0`; Flutter `>=3.22.0` | `pubspec.yaml:6-8` |
| Installed SDK | Flutter 3.47.5, Dart 3.13.4 | `flutter --version` |
| Android SDK levels | `compileSdk=37`; `minSdk`/`targetSdk` Flutter-managed | `android/app/build.gradle.kts:45,58-59` |
| iOS deployment target | 13.0 | `project.pbxproj:363` |
| Gradle / AGP / Kotlin | Gradle 9.1.0, AGP 9.0.1, Kotlin 2.3.20 | `android/gradle/wrapper/gradle-wrapper.properties`, `android/settings.gradle.kts` |
| Platform folders | `android`, `ios`, `web`, `windows`, `macos`, `linux` | repo root |
| Verified release target | Android (CI release workflow); iOS config present but unverified and not in CI | `.github/workflows/android-release.yml:164-167` |
| Git | 562 commits; 6 author identities (one primary); `.git` = 44.7 MB | `git rev-list --count HEAD`, `git shortlog -sne` |
| Working-tree size | ~15 GB incl. `.trees/`, `build/`, `node_modules/`; `lib/` is 395 Dart files | `Get-ChildItem ... Measure-Object` |
| Branches / worktrees | 42 local branches + 68 remote refs; **20 worktrees** under `.trees/` and `.kilo/worktrees/` | `git branch -a`, `git worktree list` |

### Last 20 commits (as recorded)

```
084ea30 docs(state): record responsive/adaptive push window
2dbe433 docs(state): record responsive/adaptive wave commit 5c67c9b
5c67c9b feat(responsive): adaptive layouts, safe areas, and tablet/landscape fixes
2f8dd3c docs(state): record audit fix-all wave 2 and catalog truncation root cause
ec3758d docs(state): record audit fix-all wave 1 and refresh test/coverage badges
529ef94 docs(state): record brand wave push and CI proof
1351a8d docs(brand): record raster brand exception and wave close-out
97af216 test(brand): pin asset rules, logo tones, invoice logo, and 2.0 app bar
d63d8f3 feat(brand): render logo across app surfaces and invoice PDF
790e9b1 feat(brand): add logo assets, platform icons, and native splash
a0882bf docs(state): record Google OAuth live verification
bed8e50 fix(admin): retry a failed instapay proof thumbnail
2c76f5c docs(state): record build-phase I/O removal
c165f9d fix(ui): move build-phase data loading into initState
3f7057e fix(deep-links): keep OAuth callbacks out of GoRouter and add a safe error page
83f8b72 docs(state): record live 081/082 window and device smoke
1e783ad docs(legal): add counsel review packet
a5a30fc test(e2e): cover the InstaPay admin queue and fix device selection
926410c docs(state): record owner-gated closure wave
b5ef5f8 feat: close owner-gated gaps (InstaPay review, OAuth return, admin scoping, legal copy, device E2E)
```

---

## 3. Architecture & Structure

### Actual pattern

**Feature-first Clean Architecture, mostly honored.** Each feature has `data/`, `domain/`, `presentation/`; `core/` holds shared entities/error/utils; `shared/` holds cross-cutting UI, routing, services, theme.

```
lib/
├── core/                 entities, error (sealed Result), data codecs, utils
├── features/
│   ├── addresses/        data | domain | presentation
│   ├── admin/            data | domain | presentation (17 pages)
│   ├── auth/             data | domain | presentation (+ profile widgets)
│   ├── onboarding/       data | domain | presentation
│   ├── payments/         data | domain | presentation
│   ├── settings/         data | domain | presentation
│   ├── storefront/       data | domain | presentation (catalog/cart/checkout/orders/wishlist)
│   └── support/          data | domain | presentation
├── generated/l10n/       3 generated localization files
├── shared/
│   ├── components/       AppButton, AppShell, FeedbackView, ResponsiveShell, ...
│   ├── layout/           breakpoints
│   ├── routing/          GoRouter table, paths, auth redirect
│   ├── services/         25 services incl. DI, Supabase, storage, logging
│   ├── theme/            AppColors tokens, AppTheme, contrast
│   └── widgets/          skeleton loaders, env banner
├── app.dart              composition root (317 L)
├── bootstrap.dart        startup + Sentry + error screen
├── main.dart             production entry
└── main_smoke.dart       debug-only on-device smoke entry
```

`README.md:61-100` claims this structure; the claim is **accurate**. There is no separate `usecases` layer except `storefront/domain/usecases/place_checkout_order_usecase.dart`, which is acceptable for a feature-first app.

### Architecture checks

| Concern | Finding | Evidence |
|---|---|---|
| State management | **BLoC/Cubit** (22 cubits). No Provider/Riverpod/GetX. Cubits are route/app-scoped, not DI singletons. | `lib/features/**/presentation/cubit/*.dart` (22 files); `app.dart:87-193` |
| Inconsistency | **6 admin pages use `StatefulWidget` + `setState` + direct repository calls** instead of cubits, while 10 other admin pages use cubits. Admin product/category/image/variant/instapay/wholesale pages orchestrate business logic in the widget. | `admin_product_edit_page.dart:97-208`, `admin_products_page.dart:49-60`, `admin_categories_page.dart:45-56`, `admin_image_manager_page.dart:74-186`, `admin_variant_editor_page.dart:55-66`, `admin_instapay_reviews_page.dart:436` |
| Local `setState` | 68 call sites; most are legitimate ephemeral UI state (obscure toggles, page index, expansion). | `rg -n "setState\(" lib` → 68 |
| DI | **GetIt lazy singletons** configured in one composition root. **`getIt<...>` appears 0 times under `lib/features/`** — features receive dependencies via constructors/`BlocProvider`. Excellent. | `lib/shared/services/service_locator.dart:88-244`; `rg "getIt<" lib/features` → 0 |
| Routing | **go_router 18**, declarative route table split from page construction and auth policy. Admin routes under one `ShellRoute`-owned `AdminCubit`. | `app_router.dart:16-191`, `route_pages.dart`, `auth_redirect.dart` |
| Layer direction | **0 presentation→data imports.** 91 presentation files import domain repository interfaces, which is the intended direction. | `rg "^import '.*data/" lib/features --glob '*.dart'` → only data↔core codecs |
| Models in UI | Domain entities only (`Product`, `Order`, `Money`); no row maps leak into widgets except admin `initialData: Map<String,dynamic>` used as a prefill bag. | `admin_product_edit_page.dart:23-30` |
| Business logic in widgets | Checkout page constructs `CheckoutCubit`; admin pages call repositories directly; invoice PDF layout lives in `domain/invoice`. | `checkout_page.dart:277-300`, admin pages above |
| File size health | Only **1 non-generated file >500 L** (`admin_instapay_reviews_page.dart`, 524 L) and 5 more >300 L. No god classes comparable to earlier audits. | `Get-ChildItem lib -Filter *.dart | Sort Length` |
| Widget size health | **8 `build()` methods >150 lines** (largest 241 L). | scripted brace-span scan: `filter_sheet.dart:106` (241), `checkout_page.dart:65` (236), `home_page.dart:68` (223), `details_page.dart:152` (222), `payment_method_page.dart:100` (221), `stitch_product_grid_card.dart:32` (174), `catalog_page.dart:58` (172), `stitch_flash_sale_card.dart:32` (158) |

---

## 4. Dependencies

**37 direct dependencies** (32 runtime + 5 dev). All are referenced from `lib/` or `test/` — no unused direct package found. **218 packages** are locked transitively. No direct package is marked discontinued on pub.dev. Versions below: `current` from `pubspec.lock`, `latest` from pub.dev API on 2026-11-15.

### Runtime dependencies

| Package | Current | Latest | Purpose | Used? |
|---|---|---|---|---|
| `flutter_svg` | 2.3.0 | 2.4.0 | SVG assets | ✅ 2 files |
| `bloc` | 9.2.1 | 9.2.1 | Cubit core | ✅ 22 |
| `equatable` | 2.1.0 | **3.0.0** | Value equality | ✅ 39 |
| `flutter_bloc` | 9.1.1 | 9.1.1 | Widget bindings | ✅ 155 |
| `get_it` | 9.2.1 | 9.3.0 | DI container | ✅ composition root |
| `go_router` | 18.0.1 | 18.1.4 | Routing | ✅ 86 |
| `intl` | 0.20.3 | 0.20.3 | Dates/numbers/currency | ✅ 5 |
| `fl_chart` | 0.71.0 | **1.3.1** | Admin revenue chart | ✅ 2 (intentionally pinned, `pubspec.yaml:22-26`) |
| `sentry_flutter` | 9.30.0 | **10.4.0** | Crash reporting | ✅ 5 |
| `shared_preferences` | 2.5.5 | 2.5.6 | Non-sensitive local cache | ✅ 39 |
| `flutter_secure_storage` | 11.1.1 | 11.2.0 | Encrypted PII/session | ✅ 2 |
| `cached_network_image` | 4.0.0 | 4.0.7 | Image disk/memory cache | ✅ 6 |
| `supabase_flutter` | 2.17.2 | 2.18.3 | Backend SDK | ✅ 71 |
| `url_launcher` | 6.3.2 | 6.3.3 | Support links | ✅ 3 |
| `uuid` | 4.6.0 | 4.6.0 | Storage object keys | ✅ 2 |
| `webview_flutter` | 4.14.1 | 4.14.1 | Paymob hosted checkout | ✅ 2 |
| `image_picker` | 1.2.3 | 1.2.4 | Proof/review/admin images | ✅ 11 |
| `connectivity_plus` | 7.3.1 | 7.3.2 | Interface signal | ✅ 2 |
| `internet_connection_checker_plus` | 3.1.2 | 3.1.2 | Reachability truth | ✅ 2 |
| `flutter_local_notifications` | 22.3.0 | **23.0.2** | Local order alerts | ✅ 3 |
| `onesignal_flutter` | 5.6.10 | 5.8.0 | Push scaffold | ✅ 2 |
| `share_plus` | 13.3.0 | 13.3.1 | Product/CSV/invoice share | ✅ 1 |
| `app_links` | 7.2.1 | 7.2.2 | Deep links | ✅ 1 |
| `permission_handler` | 13.0.2 | 13.0.2 | Notification permission | ✅ 1 |
| `flutter_image_compress` | 2.5.1 | 2.5.1 | Upload compression | ✅ 2 |
| `skeletonizer` | 3.0.0 | 3.0.0 | Skeleton loaders | ✅ 6 |
| `local_auth` | 3.0.2 | 3.0.2 | Biometric app lock | ✅ 2 |
| `pdf` | 3.13.0 | 3.13.1 | Invoice PDF | ✅ 1 |
| `printing` | 5.15.0 | 5.15.1 | Invoice save/share | ✅ 1 |
| `path_provider` | 2.1.6 | 2.1.6 | CSV temp file | ✅ 1 |
| `package_info_plus` | 10.2.1 | 10.2.2 | Forced-update version | ✅ 2 |
| `photo_view` | 0.15.0 | 0.15.0 | Pinch-zoom gallery | ✅ 2 |

### Dev dependencies

| Package | Current | Latest | Purpose | Used? |
|---|---|---|---|---|
| `flutter_test` | SDK | — | Tests | ✅ 382 files |
| `bloc_test` | 10.0.0 | 10.0.0 | Cubit tests | ✅ 14 |
| `flutter_lints` | 6.0.0 | 6.0.0 | Lint ruleset | ✅ `analysis_options.yaml:10` |
| `mocktail` | 1.0.5 | 1.0.5 | Mocking | ✅ 67 |
| `fake_async` | 1.3.3 | 1.3.3 | Timer tests | ✅ 6 |
| `http` | 1.6.0 | 1.6.0 | Test probes | ✅ 2 |

### Dependency findings

| Severity | Finding | Evidence |
|---|---|---|
| Low | Four direct majors are behind: `equatable` 2→3, `sentry_flutter` 9→10, `flutter_local_notifications` 22→23, `fl_chart` 0.x→1.x (the last intentionally pinned by the Dart SDK floor). | table above; `pubspec.yaml:22-26` |
| Low | `flutter pub get` reports "95 packages have newer versions incompatible with dependency constraints." Transitive currency drift, no known vulnerability check performed. | `flutter pub get` output |
| Low | `flutter_image_compress_common` and `sentry_flutter` still apply the Kotlin Gradle Plugin. Flutter warns future SDKs will fail builds until they migrate to built-in Kotlin. | `flutter build apk --debug` warning |

---

## 5. Feature Completeness Matrix

Legend: ✅ Complete · 🟡 Partial · ❌ Missing · 🔴 Broken.

| Feature | Status | Evidence / note |
|---|---|---|
| Splash | ✅ | Animated logo + remote-config gate with bounded wait: `splash_page.dart:35-80` |
| Onboarding | ✅ | PageView, localized copy, completion flag: `onboarding_page.dart:98`, `local_onboarding_repository.dart:11-35` |
| Auth — email/password | ✅ | Sign up/in/reset through Supabase: `supabase_auth_repository.dart:37,66,109` |
| Auth — social | 🟡 | Google implemented; Apple button gated by provider enablement (Apple is disabled per `STATE.md:61`): `sign_in_page.dart:164-172` |
| Auth — phone OTP | ❌ | No phone provider, no OTP screen. Only email: `supabase_auth_repository.dart` (no `signInWithOtp`) |
| Auth — forgot password | ✅ | Email reset + deep-link recovery page: `forgot_password_page.dart`, `reset_password_page.dart`, `deep_link_parser.dart` |
| Auth — email verification | 🟡 | Server blocks unverified sign-in (`supabase_auth_repository.dart:205`), but no dedicated verify/resend UI |
| Auth — session persistence | ✅ | Encrypted Supabase session in Keystore/Keychain, one-time migration from prefs: `supabase_config.dart:59-66`, `supabase_secure_storage.dart:21-70` |
| Auth — logout | ✅ | `auth_cubit.dart:173-210`, wipes local PII/order snapshots |
| Profile & settings | 🟡 | View + name/phone update (`auth_cubit.dart:145`); avatar upload service exists but no profile UI path; settings cover theme/language/notifications/biometrics |
| Addresses | ✅ | CRUD, default address, encrypted at rest: `addresses_page.dart`, `local_address_repository.dart:68,96,107` |
| Product listing | ✅ | Supabase catalog + categories: `supabase_catalog_repository.dart:104-140`, `catalog_cubit.dart:92-117` |
| Categories | ✅ | Category grid + filtering: `categories_page.dart`, `catalog_cubit.dart:175` |
| Filters | ✅ | Category, color, price, weight, width, keyword, in-stock, sell-by-length, rating, remnants: `catalog_cubit.dart:198-241`, `filter_sheet.dart` |
| Sorting | ✅ | 5 sort options: `catalog_filters.dart`, `catalog_sort_bar.dart` |
| Search — debounce | ✅ | 300 ms debounce: `catalog_cubit.dart:177-193`, `AppDurations.searchDebounce` |
| Search — history | ✅ | Last 10 terms persisted: `recent_searches_store.dart:5-33` |
| Search — server suggestions | 🟡 | RPC `search_suggestions` exists (migration 055) but the client **never calls it**; suggestions are a client-side name matcher: `search_suggestions_bar.dart:6-10`. README claims server-side suggestions (`README.md:20`). |
| Pagination / infinite scroll | ❌ | Fixed `limit(100)`, full list loaded then filtered client-side; truncation notice only: `supabase_catalog_repository.dart:69,104`; no `loadMore`/`hasMore` anywhere |
| Product details | ✅ | Gallery, pinch-zoom, variants, stock, size guide, related, reviews: `details_page.dart:241-314` |
| Product variants | ✅ | Size/color/stock selector: `variant_selector.dart`; variant table + RPCs |
| Product reviews | ✅ | Server-enforced buy-to-review, photo reviews, admin moderation: migration `057`, `069:76-151`, `reviews_section.dart` |
| Related products | ✅ | `details_page.dart:301-314`, `fetchRelated` bounded to 8 |
| Cart — add/remove/update | ✅ | `cart_cubit.dart`, `cart_page.dart:21-80` |
| Cart — persistence | ✅ | SharedPreferences (non-sensitive): `local_cart_repository.dart:14-25`, `storefront_persistence.dart:17-49` |
| Cart — price calculation | ✅ | `Money` minor units; premium/wholesale mirrors client estimate, server authoritative: `cart_cubit.dart:40-44`, `app.dart:156-164` |
| Promo codes | ✅ | Server `validate_coupon` + applied atomically in checkout RPC: migration `066`; `checkout/widgets/checkout/coupon_card.dart:12-15` |
| Wishlist | ✅ | Local-first + Supabase sync for signed-in users: `wishlist_page.dart`, `supabase_wishlist_repository.dart:9-32`, migration `075` |
| Checkout flow | ✅ | Address → payment method → review → confirmation: `checkout_page.dart:65-300` |
| Shipping options | 🟡 | Zone fee + ETA calculated server-side from governorate (7 Egyptian zones); no multi-option selection at checkout: migration `009:40-70`, `013:152-154` |
| Order summary | ✅ | Server totals card after order creation: `server_totals_card.dart` |
| Payment — Paymob | ✅ | Real orchestration via Edge Functions, HMAC-SHA512 verified fail-closed, WebView checkout: `paymob_payment_service.dart:45`, `supabase/functions/paymob-callback/index.ts:97-108` |
| Payment — InstaPay | ✅ | Transfer-proof upload + admin review queue + review Edge Function: `instapay_instructions_page.dart`, migration `082` |
| Payment — COD | ✅ | Server `confirm_cod_payment` RPC: `paymob_payment_service.dart:100-150` |
| Orders — history | ✅ | Tabs for active/completed/cancelled, status pills: `orders_page.dart:79-97` |
| Orders — tracking | 🟡 | Status timeline only; no carrier or tracking number anywhere (`rg "trackingNumber"` → 0): `order_status_timeline.dart:25-64` |
| Orders — cancel | ❌ | Customer has no cancel action; only admin can cancel: `admin/.../fulfillment_actions.dart:59`; customer `order_card.dart:110-119` offers reorder only |
| Orders — reorder | ✅ | One-tap reorder revalidates stock/prices: `order_card.dart:110-119`, `reorder_cubit.dart` |
| Notifications — local | ✅ | Order-status/back-in-stock local notifications: `notification_service.dart:65-150` |
| Notifications — push | 🟡 | OneSignal wrapped and env-gated; no key = no-op. Server push function exists (`push-order-status`), delivery not verified in this audit | `push_service.dart:103-140`, `config/env.staging.json` |
| Deep links | 🟡 | Custom scheme `albatal://` wired Android + iOS; HTTPS universal links need `assetlinks.json`/AASA, not shipped: `AndroidManifest.xml:60-66`, `deep_link_parser.dart:5-60` |
| Localization ar/en + RTL | ✅ | 620 keys in each ARB (verified parity), RTL tests, generated l10n committed: `l10n/app_en.arb`, `l10n/app_ar.arb`, `test/accessibility/accessibility_test.dart:56` |
| Theming light/dark | ✅ | Full token palette + Material 3 themes: `app_colors.dart:11-60`, `app_theme.dart:15-60` |
| Admin / seller | ✅ | 17 routes: dashboard, orders, order detail, inventory, catalog, products, product edit, categories, images, variants, coupons, wholesale prices, customers, reviews, InstaPay queue, sales dashboard, catalog hub: `app_router.dart:116-175` |
| Analytics | 🟡 | `product_view`, `add_to_cart`, `checkout_start`, `purchase` constants defined; **only checkout_start and purchase are emitted**. | `analytics_service.dart:52-55`; `checkout_cubit.dart:251,303`; no other emitters |
| Crash reporting | ✅ | Sentry optional via build-time DSN, PII scrubbing, `sendDefaultPii=false`: `bootstrap.dart:49-67`, `sentry_crash_reporting_service.dart` |
| Logging | ✅ | Central `Log` with levels, release warning floor: `bootstrap.dart:36-38`, `logger.dart` |

---

## 6. Backend & Data Layer

### Backend type

**Supabase** (Postgres 15, Auth, Storage, Realtime, Deno Edge Functions). No Firebase, no Firestore, no GraphQL server. Base URLs are build-time injected (`EnvConfig`, `lib/shared/services/env_config.dart:27-32`); staging template: `https://zvpjng…supabase.co` (`config/env.staging.json:2`); production template is a placeholder (`config/env.production.json:2`).

### Schema

- **83 migration files** (`001`–`082`, with `023` missing and two unpadded lineage stubs `61_*`, `62_*` that are intentionally empty comments). `README.md:149` still says "001–067".
- **25 tables**, all with `ENABLE ROW LEVEL SECURITY`: `addresses`, `analytics_events`, `app_config`, `cart_items`, `categories`, `coupons`, `error_logs`, `flash_sales`, `instapay_proofs`, `notifications`, `order_items`, `orders`, `payments`, `product_images`, `product_reviews`, `product_variants`, `products`, `profiles`, `rate_limits`, `shipping_config`, `shipping_zones`, `state_transitions`, `stock_restorations`, `wholesale_price_lists`, `wishlists`.
- **82 `CREATE POLICY` statements** across migrations; storage buckets `product-images` (public read) and `avatars` (owner-only) with folder-scoped policies (`005_storage_buckets.sql:10-80`).
- **47 migration files contain `SECURITY DEFINER`**. Spot-checked hardening: `079_lock_stock_restorations.sql:55-56` (`SET search_path = ''`), `082_admin_list_instapay_proofs.sql:40-41` (`search_path = public, pg_temp`). A per-function exhaustive `search_path` audit was **not** performed.
- Key RPCs: `create_checkout_order`, `confirm_cod_payment`, `validate_coupon`, `update_order_status`, `review_instapay_proof`, `submit_product_review`, `sync_wishlist`, `admin_upsert_product`, `admin_sales_overview`, `rate_limit_take`.

### Client surface

| Surface | Count / evidence |
|---|---|
| `.rpc(` calls | 18 (`rg "\.rpc\(" lib`) |
| Edge Function invocations | 5: Paymob initiate/confirm, InstaPay proof submit, InstaPay review, account delete (`functions.invoke` grep) |
| Edge Functions in repo | 10: `checkout`, `paymob-initiate`, `paymob-callback`, `cancel-expired-orders`, `send-order-notification`, `push-order-status`, `delete-account`, `instapay-initiate`, `instapay-submit-proof`, `instapay-review` |
| Models | Manual `fromMap`/codecs + `safe_parse.dart`; **no `json_serializable`/`freezed`**. 25 serialization functions, 3 dedicated codecs (`address`, `profile`, `order`). Null safety is defensive: every loosely typed row goes through total accessors. |
| Errors | Sealed `Result<T>` (`Success`/`Failure`), `AppError` with machine-readable `code`, `Result.guard` used 48 times. No empty `catch` blocks found. |
| Realtime | Payment status watcher + orders refresh (`payment_status_watcher.dart`, `orders_cubit.dart`) |
| Token refresh | Supabase SDK handles refresh; session storage is encrypted; `refresh_token_reuse_interval=10` in config |
| Timeouts | Explicit on payment RPCs (30 s) and payment watchers; not universal across every repository call |

### Local storage & offline

| Data | Store | Evidence |
|---|---|---|
| Cart, wishlist, recent searches, recently viewed, settings, onboarding | `SharedPreferences` (cleartext, non-sensitive) | `storefront_persistence.dart:17-49`, `recent_searches_store.dart` |
| Addresses, local order snapshots, Supabase session | `flutter_secure_storage` (Keystore/Keychain) | `secure_store.dart:20-60`, `supabase_secure_storage.dart:21-70` |
| Product catalog | In-memory + persistent JSON cache with 5-min TTL and offline fallback | `supabase_catalog_repository.dart:26-74`, `catalog_persistent_cache.dart` |
| Images | `CachedNetworkImage` disk + memory, decode budget per slot | `product_image_resolver.dart:40-70` |

**Offline behavior:** catalog and details can restore from cache and show an offline banner (`catalog_status_guard.dart:12-30`, `offline_banner.dart`); cart/wishlist keep working locally; checkout, orders, admin, and payments require the network and surface localized error states. There is **no write queue / offline order submission**.

### Backend security posture

| Control | Status | Evidence |
|---|---|---|
| Checkout authenticates `auth.uid()` | ✅ | `supabase/functions/checkout/index.ts:35-58` |
| Paymob HMAC fail-closed | ✅ | `paymob-callback/index.ts:97-108`; `requireSecret` helper |
| Service-role key never client-side | ✅ | Only in Edge Function env (`supabase/functions/*/index.ts`); no service-role strings in `lib/` |
| RLS on every table | ✅ | 25/25 tables (scan above) |
| Admin checks server-side | ✅ | `assert_admin` / `is_admin` policies: `003_auth_profiles_and_hardening.sql:30-94` |
| Storage policies | ✅ | `005_storage_buckets.sql:10-80` |
| Rate limits | ✅ | `rate_limits` table + `rate_limit_take`; coupon/review/payment throttles |
| Audit trail | ✅ | `state_transitions`, `audit_order_status_change`, `audit_payment_status_change` |

---

## 7. Code Quality

### Gates (run first-party on this tree)

| Gate | Result | Evidence |
|---|---|---|
| `flutter pub get` | ✅ Success | `Got dependencies!` |
| `flutter analyze --no-pub` | ✅ **No issues found!** (162 s) | analyzer output |
| `flutter test --no-pub --coverage` | ✅ **2,138 / 2,138 passed** (6 min 04 s) | test log tail: `06:04 +2138: All tests passed!` |
| Line coverage | ✅ **98.65%** (`13,686 / 13,873` lines) | `coverage/lcov.info` (final post-run file) |
| `dart format` | Not run (read-only brief); STATE claims 0 changed on 777 files | `STATE.md:13` |
| CI-equivalent secret scan | ✅ No tracked `.env`/keystore/JWT-like secret found | `git ls-files` scan + pattern scan |

### Lint configuration

`analysis_options.yaml` includes `package:flutter_lints/flutter.yaml` plus 10 explicit rules (`prefer_single_quotes`, `use_build_context_synchronously`, `avoid_print`, `cancel_subscriptions`, `prefer_const_constructors`, `use_key_in_widget_constructors`, `use_super_parameters`, `unawaited_futures`, `directives_ordering`, `depend_on_referenced_packages`). It is **not** an aggressive ruleset like `very_good_analysis`; `discarded_futures` was evaluated and rejected (`analysis_options.yaml:24-26`). Result is still 0 issues, which is credible.

### Metrics

| Metric | Value | Evidence |
|---|---|---|
| Dart files under `lib/` | 395 (3 generated) | file count |
| Non-generated files >300 L | 6 | largest `admin_instapay_reviews_page.dart` 524 L |
| `build()` methods >150 L | 8 | span scan (section 3) |
| TODO / FIXME / HACK | **0** | `rg` (the two "XXX" hits are phone-mask text in `phone_validator.dart:13,20`) |
| Empty catch blocks | **0** | `rg "catch \([^)]*\) \{\s*\}"` |
| Catch blocks total | 120 | `rg "catch"` |
| `Result.guard` boundaries | 48 | `rg "Result.guard"` |
| `// ignore:` suppressions | 14 (2 in generated l10n) | mostly justified platform deprecations |
| Hardcoded `Text('...')` | 29 hits, almost all string interpolation (`'#${o.id}'`, `'${v.size} / ${v.color}'`); **real untranslated copy** is the invoice PDF (`invoice_pdf_builder.dart:86-108`) and a debug-only OneSignal dialog (`push_verification_listener.dart:80-92`, guarded by `kDebugMode`) | scan |
| Hardcoded colors | Token system is real: all UI colors come from `AppColors`; exceptions are the intentional fabric swatch map (`catalog_constants.dart:29-76`) and white/black overlays in hero/gallery | scan |
| Raw numeric `EdgeInsets` | 57 | spacing scale is not tokenized |
| Dead code | Empty `lib/core/helper/` directory; `AnalyticsService.productView/addToCart` constants with no emitters | `Get-ChildItem lib/core/helper`, `analytics_service.dart:52-55` |

### Error handling quality

- Repositories return `Result<T>` and never throw into UI (`core/error/result.dart:1-70`).
- UI states are centralized in `FeedbackView` (loading/empty/error with retry), used by 29 files (`shared/components/feedback_view.dart:7-112`).
- Failure codes drive localized copy (`core/error/failure_codes.dart`, `shared/l10n/failure_copy.dart`).
- No swallowed exception found without a log or a deliberate fail-soft comment. `AnalyticsService.flush` intentionally swallows and re-queues (`analytics_service.dart:70-86`).

### Naming & consistency

Consistent: `snake_case` files, `*_cubit.dart` / `*_state.dart`, one public widget per file, `App*` shared components. One inconsistency: admin pages mix `get*` and `fetch*` repository verbs (`admin_repository.dart`), and admin CRUD bypasses the cubit layer (section 3).

---

## 8. UI/UX Assessment

### Design system

| Layer | Status | Evidence |
|---|---|---|
| Color tokens | ✅ Central `AppColors` (26 light/dark semantic tokens + gold accents) | `app_colors.dart:11-60` |
| Theme | ✅ Material 3 `ThemeData` for light/dark, component themes for buttons/cards/inputs/appbar | `app_theme.dart:15-163` |
| Typography | ✅ Montserrat display/headlines + Inter body, variable fonts | `app_theme.dart:66-90`, `pubspec.yaml:74-80` |
| Spacing / radius | 🟡 Radius tokens exist (`cardRadius`, `controlRadius`); spacing is raw `EdgeInsets` (57 sites), no spacing scale | `app_theme.dart:12-13` |
| Reusable components | ✅ `AppButton`, `AppCard`, `AppShell`, `FeedbackView`, `ResponsiveShell`, `ResponsiveScaffold`, `BrandLogo`, `AppImage`, stitch kit | `lib/shared/components/`, `lib/shared/components/stitch/` |
| Responsive primitives | ✅ Breakpoints 600/840/1200, NavigationRail ≥840, adaptive sheets, safe bottom bar | `shared/layout/breakpoints.dart:7-20`, `app_shell.dart:72-100` |
| Motion | 🟡 Splash/gallery/skeletons only; skeleton animations honor `disableAnimations`, splash does not | `splash_page.dart:37-52`, `catalog_skeleton.dart:25` |
| Images | ✅ Single resolver: HTTPS-only, cached, sized decode, texture fallback | `product_image_resolver.dart:40-90` |
| Skeletons | ✅ 6 skeleton widgets + `Skeletonizer` | `lib/shared/widgets/skeleton/`, `orders_page.dart` |

### Screen inventory & state coverage

`L` = loading, `E` = empty, `Err` = error/retry, `R` = responsive wrapper/max-width. Derived from source scan; “implicit” means the page delegates to a shared widget that owns the state.

| Screen | Path | L | E | Err | R | Note |
|---|---|---|:--:|:--:|:--:|---|
| Splash | `onboarding/presentation/pages/splash_page.dart` | — | — | — | n/a | Animated, config-gated |
| Onboarding | `.../onboarding_page.dart` | — | — | ✅ | — | PageView; landscape floor |
| Home | `storefront/.../home_page.dart` | ✅ | ✅ | ✅ | ✅ | Hero carousel, flash sale, skeleton |
| Categories | `.../categories_page.dart` | ✅ | implicit | ✅ | — | Grid; category images |
| Catalog | `.../catalog_page.dart` | ✅ | ✅ | ✅ | ✅ | Search/filter/sort/truncation notice |
| Product details | `.../details_page.dart` | ✅ | ✅ | ✅ | ✅ | 2-column ≥900; gallery/related/reviews |
| Cart | `.../cart_page.dart` | ✅ | ✅ | ✅ | ❌ | Full-width on tablet (no max width) |
| Wishlist | `.../wishlist_page.dart` | ✅ | ✅ | ✅ | 🟡 | Adaptive grid ratio, but no shell cap |
| Checkout | `.../checkout_page.dart` | ✅ | ✅ | ✅ | ✅ | 2-column ≥900 |
| Order success | `.../order_success_page.dart` | — | ✅ | ✅ | ❌ | Centered column, no cap |
| Orders | `.../orders_page.dart` | ✅ | ✅ | ✅ | ✅ | Tabs + timeline + reorder |
| Sign in | `auth/.../sign_in_page.dart` | ✅ | — | ✅ | ✅ | OAuth + redirect |
| Sign up | `.../sign_up_page.dart` | ✅ | — | ✅ | ✅ | Password rules |
| Forgot password | `.../forgot_password_page.dart` | ✅ | — | ✅ | ❌ | No max width |
| Reset password | `.../reset_password_page.dart` | ✅ | — | implicit | — | Deep-link target |
| Profile | `.../profile_page.dart` | — | — | — | ❌ | Guest/authenticated views, full width |
| Addresses | `addresses/.../addresses_page.dart` | ✅ | ✅ | ✅ | ✅ | Adaptive sheet |
| Settings | `settings/.../settings_page.dart` | ✅ | — | ✅ | ✅ | Theme/lang/notifications/biometrics |
| Maintenance | `.../maintenance_page.dart` | — | — | — | — | Remote-config gate |
| Payment method | `payments/.../payment_method_page.dart` | ✅ | ✅ | ✅ | ✅ | Paymob/InstaPay/COD |
| Paymob checkout | `.../paymob_checkout_page.dart` | ✅ | — | ✅ | ❌ | WebView intentionally full-width |
| InstaPay instructions | `.../instapay_instructions_page.dart` | ✅ | ✅ | ✅ | ✅ | Proof upload |
| Support | `support/.../support_page.dart` | — | — | ✅ | ✅ | WhatsApp/email |
| Privacy / Terms / Shipping / Returns | `support/.../privacy_policy_page.dart`, `terms_of_service_page.dart`, `shipping_policy_page.dart`, `returns_policy_page.dart` | — | — | — | ✅ | Static legal copy |
| Admin dashboard | `admin/.../admin_dashboard_page.dart` | ✅ | ✅ | ✅ | ✅ | Nav hub |
| Admin orders / detail | `admin_orders_page.dart`, `admin_order_detail_page.dart` | ✅ | ✅ | ✅ | ✅ | Fulfillment actions |
| Admin inventory / sales | `admin_inventory_page.dart`, `admin_sales_dashboard_page.dart` | ✅ | ✅ | ✅ | ✅ | Low stock, revenue chart |
| Admin catalog | `admin_catalog_page.dart`, `admin_products_page.dart`, `admin_product_edit_page.dart`, `admin_categories_page.dart`, `admin_image_manager_page.dart`, `admin_variant_editor_page.dart` | 🟡 | 🟡 | ✅ | ✅ | Mixed cubit/setState |
| Admin customers / reviews / coupons / wholesale / InstaPay | `admin_customers_page.dart`, `admin_reviews_page.dart`, `admin_coupons_page.dart`, `admin_wholesale_prices_page.dart`, `admin_instapay_reviews_page.dart` | ✅ | ✅ | ✅ | ✅ | Some state in cubits, some in widgets |

### Accessibility

- 2 dedicated test files (`test/accessibility/accessibility_test.dart`, `accessibility_semantics_test.dart`) cover merged labels, labelled buttons, selected states, image labels, reduce-motion.
- WCAG AA contrast is pinned by `test/shared/theme/contrast_audit_test.dart:32-60` for both themes.
- 46 explicit `Semantics`/`tooltip` references; many more implicit from `Text`/`IconButton`.
- Weak spots: only 2 `disableAnimations` checks (skeletons), splash animation ignores reduce-motion; card/grid tap targets rely on `InkWell` padding, not a global 48 dp token; no screen-reader walkthrough evidence in the repo.

### Visual consistency issues that would show in a demo

1. Cart, profile, forgot-password, and order-success pages have no max-width/Responsive shell — they stretch edge-to-edge on tablets while checkout/details use 2-column layouts (`cart_page.dart:19-85`, `profile_page.dart:15-27`, `forgot_password_page.dart:32`, `order_success_page.dart`).
2. Android launcher label is `albatal_store`; iOS display name is `Albatal Store`; in-app brand is "Al Batal Elite" (`AndroidManifest.xml:16`, `Info.plist:13-14`, `app.dart:306`).
3. Default locale is forced to English regardless of device language (`settings_state.dart:10`, `app.dart:311`); Arabic users must switch manually.
4. Invoice PDF is English-only, including "Premium Fabrics"/"INVOICE"/"Customer" (`invoice_pdf_builder.dart:86-108`), so the “full Arabic” claim has an admin-visible exception.
5. iOS is portrait-only while the app now supports tablet/landscape on Android (`Info.plist:71-79`).

---

## 9. Testing & CI/CD

### Test suite

| Metric | Value |
|---|---|
| Test files | 382 |
| Test declarations | 2,040 (`test(`/`testWidgets(`); 2,138 executed including parameterized/loop cases |
| `expect()` calls | 5,406 |
| Result | **2,138 / 2,138 passed** in 6:04 |
| Coverage | **98.65%** lines (`13,686 / 13,873`) |
| Unit vs widget | 665 `testWidgets`; the rest unit/cubit/data |
| Integration tests | **None** (`integration_test/` absent) |
| Golden tests | 1 (`test/goldens/stitch_rtl_golden_test.dart`) |
| Performance test | 1 (`test/perf/catalog_scroll_perf_test.dart`) |
| Accessibility tests | 2 |
| Skipped tests | 0 |
| Mocking | `mocktail` + hand-written fakes/stubs in `test/helpers/` and `test/fixtures/`; composition-root injection makes this clean |
| Test quality | High: cubit branches, repository failure paths, RLS/RPC contract tests, security scrubbing, responsive 2.0x cases, golden RTL. Some large files (`admin_polish_test.dart` 991 L, `app_localizations_coverage_test.dart` 1,296 L). |

The denominator (13,873 lines) is consistent with the hand-written codebase plus the committed generated l10n; there is no coverage-config exclusion hiding a weak area. The measured 98.65% is consistent with `STATE.md:49` (98.64% at an earlier commit) and the README 98.6% badge.

### CI/CD

| Workflow | Trigger | Jobs | Evidence |
|---|---|---|---|
| `ci.yml` | push/PR to `master` | setup, analyze (format + `flutter analyze`), test + coverage floor 70%, Deno Edge Function tests, gitleaks + custom secret scan, deployment readiness (functions/migrations/config), Android release smoke | `.github/workflows/ci.yml:1-260` |
| `android-release.yml` | tags `v*`, manual | validate secrets, quality gate, build AAB+APK with production dart-defines, create GitHub release | `.github/workflows/android-release.yml:1-337` |
| `daily-triage.yml` | schedule | triage automation | file exists |

- **No iOS build job**; no macOS runner anywhere.
- **No integration_test in CI**; E2E is external: `scripts/run_device_smoke.ps1` (debug `main_smoke` + logcat) and Node suites under `supabase/tests/` (RLS, race, COD, Paymob).
- Coverage gate is 70%, far below the actual 98.65% — the ratchet comment is stale, but the gate is real (`ci.yml:99-108`).
- **Flavors:** no Android product flavors and no Xcode schemes. Environments are `--dart-define-from-file=config/env.{staging,production}.json` + `APP_ENV` banner (`config/`, `environment_banner.dart`). This is a valid approach but is **not** the “dev/staging/prod flavors” setup the brief asks about.

---

## 10. Security & Performance

### Security controls verified

| Control | Status | Evidence |
|---|---|---|
| Secrets not tracked | ✅ `git ls-files` shows only `.env.example`, docs, and server-side secret helpers; `.env*`, `secrets-*.env`, `config/env.*.local.json`, keystores, `key.properties` are gitignored | `.gitignore:11-20,28-40`; `git ls-files` scan |
| Git history secret scan | ✅ No tracked JWT-like token outside public config; `gitleaks` allowlist is limited to two documented false positives | `.gitleaks.toml`, `ci.yml` secret-scan job |
| Session storage | ✅ Hardware-backed secure storage; one-time migration from SharedPreferences; fail-closed to signed-out | `supabase_config.dart:59-66`, `supabase_secure_storage.dart:21-70` |
| PII storage | ✅ Addresses/order snapshots in `SecureStore` | `local_address_repository.dart:68,96,107` |
| HTTPS only | ✅ `usesCleartextTraffic="false"`; image resolver rejects `http://` | `AndroidManifest.xml:19`, `product_image_resolver.dart:75-80` |
| Backups | ✅ `allowBackup="false"` | `AndroidManifest.xml:19` |
| Biometric lock | ✅ Opt-in, fails closed at first frame, sign-out escape hatch | `app_lock_gate.dart`, `app.dart:271-281` |
| Paymob HMAC | ✅ Fail-closed when secret missing; canonical payload; idempotent callback | `paymob-callback/index.ts:60-110` |
| RLS | ✅ 25/25 tables; admin checks in policies | migrations scan |
| Release signing | ✅ Fail-closed: release build throws if `key.properties` incomplete or keystore missing | `android/app/build.gradle.kts:20-38` |
| R8/ProGuard | ✅ `isMinifyEnabled=true`, `isShrinkResources=true`, custom rules | `build.gradle.kts:83-90` |
| Sentry PII | ✅ `sendDefaultPii=false`, screenshot off, event scrub | `bootstrap.dart:57-66` |

### Security findings

| Severity | Finding | Evidence |
|---|---|---|
| High | **Tracked Supabase config targets production while labelled staging.** `project_id = "alxwvy…"` is the production ref (`STATE.md:79`), and the staging deploy script runs `supabase link` + `db push --linked`. A `db push` without an explicit link can mutate production. | `supabase/config.toml:14`, `scripts/deploy-staging.sh:27,31`, `STATE.md:79` |
| High | **Credential rotations still open.** `OWNER_ACTIONS.md` records an exposed `sbp_` token to rotate; `STATE.md:193` records a staging service-role key pasted into chat that the owner should rotate. No live `sbp_` token was found in the current tree or sampled history, but rotation cannot be verified from the repo. | `OWNER_ACTIONS.md:40-44`, `STATE.md:193` |
| High | **iOS bundle id is a placeholder** (`com.example.albatalStore`), while Android ships `com.albatal.elite`. | `ios/Runner.xcodeproj/project.pbxproj:385` |
| High | **No Apple privacy manifest** (`ios/Runner/PrivacyInfo.xcprivacy` absent). App Store submissions using required-reason APIs need it. | `Test-Path` = False; `ios/Runner/` listing |
| High | **Photo-library usage description missing** while three flows pick gallery images and the deployment target is iOS 13.0 (pre-PHPicker path needs the key). | `ios/Runner/Info.plist:40` only has FaceID; `instapay_instructions_page.dart:83`, `review_submit_sheet.dart:14-15`, `admin_image_manager_page.dart:23-24`; target at `project.pbxproj:363` |
| Medium | No certificate pinning; owner accepted this in 2026-09-15 (`docs/audit/2026-09-15/scores.json`). Supabase/HTTPS only. | prior audit record |
| Low | CI release builds are not obfuscated (`--obfuscate` absent) and disable icon tree-shaking (`--no-tree-shake-icons`). R8 still minifies Java/Kotlin. | `android-release.yml:164-167` |
### Performance

| Aspect | Assessment | Evidence |
|---|---|---|
| Catalog lookup | O(1) id index + memoized derived views + 5-min TTL | `supabase_catalog_repository.dart:44-74`, `catalog_cubit.dart` |
| Rebuild scope | 16 `buildWhen` guards; `BlocSelector` for badges; count-scoped shell | `app_shell.dart:24-60` |
| Lists | 30 builder/separated usages; cart and admin lists lazy | `cart_page.dart:58`, grep |
| Images | Cached, memory/disk budgets, `gaplessPlayback` | `product_image_resolver.dart:40-70` |
| Assets | 3.5 MB total; bundled runtime brand PNGs ~1.0 MB + fonts 1.6 MB | `assets/` scan |
| Heavy work in build | No network calls in `build()`; earlier audit fixed all and this tree keeps cubit creation in `initState` | `app.dart:85-204`, `details_page.dart` |
| Pagination | ❌ 100-row ceiling, client-side filter over the full list | `supabase_catalog_repository.dart:69,104` |
| Indexes | Trigram indexes for product/customer search, keyset index for profiles | migrations `055:11-12`, `063`, `064` |
| App size | Fresh debug APK: 230.1 MB (debug/JIT, not representative). Release splits from 2026-10-27: 27.0–30.5 MB per ABI. A fresh `--analyze-size` was not run. | `build/app/outputs/flutter-apk/` listing |

---

## 11. Build & Run Health

| Check | Result | Exact output / note |
|---|---|---|
| `flutter pub get` | ✅ | `Got dependencies!` — 95 transitive packages have newer incompatible versions |
| `flutter analyze --no-pub` | ✅ | `No issues found! (ran in 162.0s)` |
| `flutter test --no-pub --coverage` | ✅ | `06:04 +2138: All tests passed!` |
| `flutter build apk --debug` | ✅ **PASS** | `√ Built build\app\outputs\flutter-apk\app-debug.apk` in **242.3 s**; artifact 230.1 MB (debug/JIT) |
| Local release build | **UNKNOWN** (not run) | Signing material exists: `android/key.properties` is complete and the Gradle-relative target `android/app/release-key.jks` is present (`Test-Path` True). Only the debug APK was requested/built. |
| iOS build | **UNKNOWN** | Not run: Windows host, no CocoaPods/SPM verification, no iOS CI job |

**Build note (KGP):** The debug build succeeded, but Flutter warned that the app uses plugins applying the Kotlin Gradle Plugin (`flutter_image_compress_common`, `sentry_flutter`) and that future Flutter versions will fail the build until those plugins migrate to built-in Kotlin. This is a forward-compatibility risk, not a current failure.

**Debug artifact:** `build/app/outputs/flutter-apk/app-debug.apk`, 230.1 MB, built 2026-11-15 23:02. The size is JIT/debug and is not representative of release; the last release split APKs (2026-10-27) were 27.0–30.5 MB per ABI. A fresh `--analyze-size` was not run.

**Platform config issues found:**

- Android: internet/network/notifications/vibrate/biometric permissions declared; cleartext disabled; backup disabled; custom-scheme intent filter present. Launcher label is `albatal_store`, not the brand (`AndroidManifest.xml:16`).
- iOS: `albatal` URL scheme registered, Face ID description present, no photo-library description, portrait-only orientations, placeholder bundle id, no privacy manifest.
- Web/desktop: folders exist and `.metadata` lists them, but no CI or verification; the app depends on WebView/Paymob and secure storage, so web is **not** a supported release target. Treat desktop/web as template scaffolding.

---

## 12. Documentation & Portfolio Readiness

| Asset | Status | Evidence |
|---|---|---|
| README | 🟡 Strong content, stale numbers | 269 lines; features/architecture/setup/testing; badges claim 2,132 tests and 98.6% (actual 2,138 / 98.65%); body claims 1,249 tests (`README.md:290`), 602 keys (`:36`), migrations 001–067 (`:149`) and 001–039 (`:212`), “server-side suggestions” (`:20`) |
| Screenshots | 🟡 Only 2 | `docs/screenshots/home.png` (1280×2856), `categories.png`; no auth/checkout/orders/admin/dark/RTL shots |
| Architecture diagram | ✅ ASCII tree + data flow | `README.md:61-111` |
| Setup steps | ✅ | `README.md:128-203`, `config/README.md` |
| Demo link | ❌ None | no demo/TestFlight/Play link in README |
| DESIGN.md | ✅ 17.5 KB token/component spec | repo root |
| Engineering contract | ✅ `INSTRUCTIONS.md` 27.9 KB | repo root |
| Internal docs | ✅ Extensive (116 files under `docs/`, audits, runbooks, evidence) | `docs/` |
| LICENSE | ❌ Missing file; README says “Private — not for redistribution” | `Test-Path LICENSE` = False, `README.md:325-327` |
| CHANGELOG | ❌ Missing | `Test-Path CHANGELOG.md` = False |
| `.gitignore` | ✅ Strong: env, keystores, build, node_modules, `.trees`, logs, local agent dirs | `.gitignore:1-80` |
| Store icon / splash | ✅ Android adaptive + Android 12 splash + 15 iOS icon assets + web/PWA/Windows icons | `mipmap-anydpi-v26/ic_launcher.xml`, `values-v31/styles.xml`, `AppIcon.appiconset/` |
| Privacy policy | ✅ In-app localized policy pages, but legal copy is a draft for counsel | `privacy_policy_page.dart`, `docs/legal-review-packet.md` |
| Version | 🟡 `0.1.0+1` — reads like a prototype | `pubspec.yaml:4` |
| Root hygiene | ❌ 643 KB `STATE.md`, `report_1.md` (release decision log), `analysis_before.txt`, `loop-*.md`, `FINAL_MOBILE_FIX_REPORT.md`, `.mcp.json`, `opencode.json` are tracked | `git ls-files` root listing |

### What a recruiter sees in the first 2 minutes

**Positive:** a professional README with a product story, two real screenshots, CI badges, a clear architecture section, and a design-system doc; a test suite with 2,138 passing tests and 98.6% coverage; visible security discipline (RLS, HMAC, secret scan); Arabic/English RTL support; a real backend, not a mock.

**Negative:** the repo root looks like an active AI-agent workspace (`STATE.md`, `loop-*`, `report_1.md`, `analysis_before.txt`); the README's own numbers contradict each other; there is no live demo and only two screenshots; there is no LICENSE/CHANGELOG; the iOS identity is still `com.example.*`; and the branch list has 42 local names, which reads as unfinished work.

---

## 13. Findings Table

Severity: **Critical** blocks shipping or is an active breach; **High** blocks store/release or materially damages the portfolio; **Medium** is a real gap with a workaround; **Low** is polish/hygiene.

| ID | Area | Sev | Finding | Evidence | Impact | Suggested fix |
|---|---|---|---|---|---|---|
| A-01 | iOS release | High | Bundle id is `com.example.albatalStore` | `ios/Runner.xcodeproj/project.pbxproj:385` | Cannot ship a credible App Store build; conflicts with Android id | Set `com.albatal.elite` (or owned reverse-DNS) in all configs |
| A-02 | iOS release | High | No `PrivacyInfo.xcprivacy` | `ios/Runner/PrivacyInfo.xcprivacy` absent | App Store submission rejection risk | Add privacy manifest declaring required-reason APIs |
| A-03 | Ops safety | High | Tracked Supabase config points at production while labelled staging | `supabase/config.toml:14`, `scripts/deploy-staging.sh:27,31`, `STATE.md:79` | One `db push` can mutate production | Point config at staging; require `--project-ref` in scripts |
| A-04 | Security | High | Two credential rotations still open (staging service-role, `sbp_` token) | `STATE.md:193`, `OWNER_ACTIONS.md:40-44` | Service-role bypasses RLS; exposure = full data compromise | Rotate both, purge history, record proof |
| A-05 | iOS release | High | Gallery picking has no photo-library usage description; iOS target is 13.0 | `Info.plist:40`, `instapay_instructions_page.dart:83`, `review_submit_sheet.dart:14`, `project.pbxproj:363` | Crash/permission failure on iOS 13 when attaching proof/review photo | Add `NSPhotoLibraryUsageDescription` (+ camera only if used) |
| A-06 | Portfolio | High | Public documentation contradicts the repo (tests, keys, migrations, search) | `README.md:5,6,20,36,149,212,290` vs measured 2,138/98.65/620/082 | Erodes trust in the first 2 minutes; prompts built from it would be wrong | One truth pass; generated badges preferred |
| A-07 | Auth config | Medium | Live auth `site_url` is still `http://localhost:3000`; the app passes an explicit `redirectTo`, so app-initiated recovery works, but default email links point at localhost | `STATE.md:82`; `supabase/config.toml:44` | Confusing/broken default auth emails and ops drift | Set `site_url` to `https://albatal.app` in staging and production |
| A-08 | Product | Medium | Customer cannot cancel an order | `order_card.dart:110-119` offers only reorder; `rg "cancelOrder" lib/features/storefront` → 0; only admin `fulfillment_actions.dart:59` | Incomplete post-purchase flow vs competitors | Add cancel action with server state-machine validation |
| A-09 | Product | Medium | No pagination/infinite scroll; catalog hard-capped at 100 rows | `supabase_catalog_repository.dart:69,104` | Real catalog growth silently truncates (notice only) | Keyset pagination + `loadMore`, server-side filters/search |
| A-10 | Product | Medium | Analytics emits only 2 of 4 funnel events | `analytics_service.dart:52-55`; emitters only at `checkout_cubit.dart:251,303` | No product-view/add-to-cart funnel; portfolio analytics story is thin | Emit at details/cart call sites; add tests |
| A-11 | Product | Medium | Order “tracking” is a status timeline only | `order_status_timeline.dart:25-64`; `rg "trackingNumber" lib` → 0 | Cannot answer “where is my order?” | Add carrier/tracking number to orders + UI |
| A-12 | Auth | Medium | No phone/OTP auth; Apple sign-in disabled; email verification has no resend UI | `supabase_auth_repository.dart:37-109,205`; `sign_in_page.dart:164-172` | Limits market fit and test accounts | Decide providers; add verify/resend screen |
| A-13 | Architecture | Medium | Six admin pages use `setState` + direct repository calls instead of cubits | `admin_product_edit_page.dart:97-208`, `admin_categories_page.dart:45-56`, `admin_image_manager_page.dart:74-186`, `admin_variant_editor_page.dart:55-66`, `admin_instapay_reviews_page.dart:436` | Inconsistent testability and state ownership | Extract `AdminProductFormCubit`, etc. |
| A-14 | UX | Medium | Cart/profile/forgot-password/order-success have no max-width on tablets | `cart_page.dart:19-85`, `profile_page.dart:15-27`, `forgot_password_page.dart:32`, `order_success_page.dart` | Stretched UI on tablet demos | Adopt `ResponsiveShell`/`ResponsiveScaffold` |
| A-15 | UX/i18n | Medium | Default locale forced to English; invoice PDF English-only | `settings_state.dart:10`, `app.dart:311`, `invoice_pdf_builder.dart:86-108` | Arabic-first users see English; “full Arabic” claim is false for admin invoices | Resolve system locale; localize PDF labels |
| A-16 | Deep links | Medium | Only `albatal://` works; HTTPS universal links/App Links not shipped | `AndroidManifest.xml:60-66`; AASA/assetlinks absent | Shared links open the web or nothing on other devices | Publish `assetlinks.json`/AASA + intent filters |
| A-17 | Testing | Medium | No `integration_test`; no iOS CI; E2E scripts are manual/external | `integration_test/` absent; `.github/workflows/` only Android | Regressions across navigation/native plugins escape unit tests | Add 3–5 integration flows + macOS CI job |
| A-18 | Portfolio | Medium | Root is cluttered with internal agent/loop docs; no LICENSE/CHANGELOG; 2 screenshots | `git ls-files` root; `STATE.md` 643,766 B; `docs/screenshots/` | Recruiter sees process noise, not a product | Move internals to `docs/internal/`; add license/changelog; capture 8+ screenshots |
| A-19 | Dependencies | Low | 4 direct majors behind; 95 transitive packages outdated | dependency table; `flutter pub get` output | Maintenance drift, missed fixes | Schedule upgrade wave; pin intentionally |
| A-20 | Code quality | Low | 8 build methods >150 L; 6 non-generated files >300 L | span scan; file sizes | Harder review/testing | Extract sub-widgets |
| A-21 | Build | Low | Plugins still apply Kotlin Gradle Plugin; future Flutter will fail | build warning (`flutter_image_compress_common`, `sentry_flutter`) | Future upgrade blocker | Upgrade when plugins support built-in Kotlin |
| A-22 | Store polish | Low | Version `0.1.0+1`; Android label `albatal_store`; iOS name `Albatal Store` | `pubspec.yaml:4`, `AndroidManifest.xml:16`, `Info.plist:13-14` | Prototype signal | Version 1.0.0; unify brand strings |
| A-23 | Code hygiene | Low | Empty `lib/core/helper/`; unused analytics constants | directory listing; `analytics_service.dart:52-55` | Minor dead surface | Delete or use |
| A-24 | Repo hygiene | Low | 42 local branches + 68 remote refs + 20 worktrees; stale docs (`release-readiness.md` says 22 tests/14 migrations) | `git branch -a`, `docs/release-readiness.md:5,12,53` | Noise and misleading onboarding | Archive branches/worktrees; update or delete stale docs |
| A-25 | Release | Low | No obfuscation in release CI; icon tree-shaking disabled | `android-release.yml:164-167` | Slightly larger/readable binary | Add `--obfuscate --split-debug-info`, re-enable icon shaking |
| A-26 | Security | Low | No certificate pinning (accepted risk) | prior audit record | MITM on compromised CA | Document acceptance or add pinning |

---

## 14. Tech Debt & Risk List (ranked by portfolio impact)

1. **iOS release identity is not credible** (A-01, A-02, A-05, A-15): placeholder bundle id, missing privacy manifest, missing photo permission, portrait-only. This is the single biggest “flagship” blocker.
2. **Documentation truth drift** (A-06, A-18, A-24): the README overstates search/migration completeness while carrying stale test and localization counts; internal loop docs dominate the root.
3. **Production-pointing config** (A-03) and **open credential rotations** (A-04): the highest-consequence operational risks.
4. **Missing post-purchase product features** (A-08, A-11): cancel + tracking are table stakes for an e-commerce portfolio.
5. **Scale ceiling** (A-09): 100-row catalog, client-side filter/search, no pagination. Fine at 12 products, wrong at 1,200.
6. **Analytics gap** (A-10): only checkout events, no view/add-to-cart funnel.
7. **Architecture inconsistency in admin** (A-13): the rest of the app is disciplined; admin CRUD is not.
8. **Responsive/i18n polish** (A-14, A-15): tablet width and forced-English default.
9. **Test/CI coverage of real flows** (A-17): widget tests are excellent, but no integration tests and no iOS build.
10. **Dependency/build forward-compat** (A-19, A-21): majors behind and KGP migration warning.

---

## 15. Quick Wins (<1 hour each)

| # | Action | Files |
|---|---|---|
| QW-1 | Fix README numbers: 2,138 tests, 620 keys, migrations 001–082, remove “server-side suggestions” until wired | `README.md:5-6,20,36,149,212,290` |
| QW-2 | Add `LICENSE` (private/proprietary text) and `CHANGELOG.md` | repo root |
| QW-3 | Add `ios/Runner/PrivacyInfo.xcprivacy` and `NSPhotoLibraryUsageDescription` | `ios/Runner/` |
| QW-4 | Replace iOS bundle id `com.example.albatalStore` with the Android id | `project.pbxproj:385,401,418,433` |
| QW-5 | Unify names/version: Android label, iOS display name, `version: 1.0.0+1` | `AndroidManifest.xml:16`, `Info.plist:13-14`, `pubspec.yaml:4` |
| QW-6 | Move internal docs out of the root (`STATE.md`, `report_1.md`, `analysis_before.txt`, `loop-*`, `FINAL_MOBILE_FIX_REPORT.md`) into `docs/internal/` or ignore them | root/gitignore |
| QW-7 | Point `supabase/config.toml` `project_id` at staging; add a loud comment | `supabase/config.toml:14` |
| QW-8 | Emit `product_view` and `add_to_cart`; delete constants if not used | `details_page.dart`, `cart_cubit.dart`, `analytics_service.dart` |
| QW-9 | Delete empty `lib/core/helper/`; add `.flutter-plugins-dependencies` to `.gitignore` | `lib/core/helper`, `.gitignore` |
| QW-10 | Capture 6–8 more screenshots (auth, checkout, orders, admin, dark, Arabic) and add to README | `docs/screenshots/`, `README.md:10-12` |

## 16. Major Work Items (>1 day each)

| # | Action | Likely files |
|---|---|---|
| MW-1 | **iOS release readiness:** bundle id, privacy manifest, photo permissions, orientations, verify SPM/CocoaPods build, add macOS CI job | `ios/**`, `.github/workflows/*.yml` |
| MW-2 | **Pagination + server-side search/filter:** keyset pages, `loadMore`, remove 100-row ceiling, wire `search_suggestions` | `supabase_catalog_repository.dart`, `catalog_cubit.dart`, `catalog_page.dart`, migrations/RPC |
| MW-3 | **Customer order lifecycle:** cancel with server transition rules, carrier + tracking number, notifications | `orders_page.dart`, `order_card.dart`, `orders_repository.dart`, migrations `update_order_status` |
| MW-4 | **Admin cubit refactor:** move six `setState` CRUD pages to cubits/states with tests | `admin_*_page.dart`, new `admin_*_cubit.dart` |
| MW-5 | **Analytics completion:** funnel events, screen views, admin dashboard, retention | `analytics_service.dart`, call sites, migration `053` |
| MW-6 | **Integration + device CI:** 5 happy-path flows, golden screens, real-device smoke in CI | `integration_test/`, `scripts/run_device_smoke.ps1`, workflows |
| MW-7 | **Responsive completion:** cart/profile/auth/order-success max widths, tablet screenshots, textScale 2.0 sweep | `cart_page.dart`, `profile_page.dart`, `forgot_password_page.dart`, `order_success_page.dart` |
| MW-8 | **Auth completion:** phone OTP and/or Apple sign-in, email verification/resend UX | `supabase_auth_repository.dart`, auth pages, Supabase dashboard |
| MW-9 | **Store submission package:** Play listing, privacy policy URL, data safety, screenshots, TestFlight/App Store assets | `docs/release-*`, store consoles |
| MW-10 | **Dependency upgrade wave:** equatable 3, sentry 10, local notifications 23, fl_chart 1.x after SDK floor decision | `pubspec.yaml`, affected call sites |

---

## 17. Proposed Roadmap

### Phase 0 — Truth & safety (1–2 days)
Fix everything that can mislead a reviewer or mutate production.
- README/repo truth pass (QW-1, QW-2, QW-6, QW-7)
- Rotate exposed credentials and record evidence (A-04)
- iOS identity + privacy manifest + photo permission (QW-3, QW-4)
- Add LICENSE/CHANGELOG/version/brand strings (QW-5)
- **Files:** `README.md`, `supabase/config.toml`, `ios/Runner/**`, `project.pbxproj`, `AndroidManifest.xml`, `pubspec.yaml`, root docs.

### Phase 1 — Release readiness (2–4 days)
Make a signed, shippable Android + iOS build reproducible.
- Run a local release build with the existing `android/app/release-key.jks` and record the artifact hash
- Verify iOS SPM/CocoaPods build on a Mac; add iOS CI
- Decide iOS minimum version and landscape policy
- Add release obfuscation/split-debug-info (A-25)
- **Files:** `android/key.properties` (local), `android/app/build.gradle.kts`, `ios/**`, `.github/workflows/android-release.yml`, new `ios.yml`.

### Phase 2 — Product completeness (1–2 weeks)
Close the e-commerce gaps a reviewer will test.
- Pagination + server search/filter (MW-2)
- Customer cancel + tracking number (MW-3)
- Analytics funnel (MW-5)
- Phone/Apple auth decision (MW-8)
- **Files:** `supabase_catalog_repository.dart`, `catalog_cubit.dart`, `orders_*`, `analytics_service.dart`, auth repos/pages, migrations `083+`.

### Phase 3 — Experience polish (3–5 days)
- Responsive completion for cart/profile/auth/order-success (MW-7)
- System-locale default + localized invoice PDF (A-15)
- Reduce-motion coverage for splash/gallery
- **Files:** `cart_page.dart`, `profile_page.dart`, `forgot_password_page.dart`, `order_success_page.dart`, `settings_state.dart`, `invoice_pdf_builder.dart`, `splash_page.dart`.

### Phase 4 — Verification & CI (3–5 days)
- 5 integration flows + golden screens (MW-6)
- Raise coverage floor from 70% to 90%
- Real-device smoke job; iOS build job
- **Files:** `integration_test/`, `.github/workflows/ci.yml`, `test/goldens/`.

### Phase 5 — Portfolio packaging (2–3 days)
- 8–12 screenshots incl. Arabic/dark/tablet/admin
- 60–90 s demo video/GIF; architecture diagram; case study
- Public demo or TestFlight/Play internal track
- Clean branch/worktree list; tag `v1.0.0`
- **Files:** `README.md`, `docs/screenshots/`, `docs/`, release tags.

---

## 18. Open Questions (owner-only)

1. **Target market & default language:** Egypt/Arabic-first? Should the app follow the device locale instead of defaulting to English? (`settings_state.dart:10`)
2. **Production status:** is the production Supabase project (`alxwvy…`) live with real customers? `supabase/config.toml` currently points there.
3. **Payments:** is the Paymob account live or still sandbox? Who operates the InstaPay manual review queue?
4. **Apple:** is there a paid Apple Developer account? Apple sign-in is currently disabled (`STATE.md:61`).
5. **Phone auth:** is phone/OTP required for the target market, or is email-only acceptable?
6. **Shipping:** which carrier(s) will provide tracking numbers? Is multi-option shipping (express/standard) required?
7. **Distribution:** Play Store + App Store, or direct APK/TestFlight for the portfolio?
8. **Repo visibility:** will this repo be public? If yes, should internal `STATE.md`/audit/legal docs be private?
9. **License:** proprietary/private, or an open-source portfolio license?
10. **iOS minimum version:** 13.0 is the current target; raising to 15/16 would simplify photo/permission and plugin support.
11. **Legal copy:** the privacy/terms/shipping/returns text is a draft awaiting counsel (`docs/legal-review-packet.md`). Approved?
12. **Credential rotations:** have the staging service-role key and `sbp_` token been rotated outside the repo? (`STATE.md:193`, `OWNER_ACTIONS.md:40`)

---

## 19. Limitations / What Was Not Verified

- **No live backend probing.** RLS, grants, Edge Function deployment, and production data were assessed statically from migrations/functions and repo evidence; no Supabase project was queried.
- **No real-device run** in this audit; prior device evidence exists in `DEVICE_E2E_REPORT.md` and `docs/evidence/`.
- **No iOS build.** The host is Windows; iOS configuration was inspected, not compiled.
- **No release build was executed.** The local keystore exists (`android/app/release-key.jks`), but this audit only built the fastest debug check (section 11).
- **No dependency CVE scan.** `flutter pub outdated` data was replaced by direct pub.dev queries; no `osv-scanner`/`dart pub audit` run.
- **No exhaustive per-function `SECURITY DEFINER` audit.** 47 migration files contain definer functions; two were spot-checked for pinned `search_path`.
- **Duplicate-code measurement failed** (the ad-hoc chunk-hash script produced invalid output and was discarded). Duplication is therefore **UNKNOWN** beyond the specific clusters already fixed in prior audits.
- **No coverage of generated l10n quality** beyond key parity and a smoke test.
- **Zap/DAST not run.** Security assessment is source/config review only.

---

*End of report. No source files were modified; only this document was created.*
