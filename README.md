# Al Batal Elite

A premium fabric-commerce Flutter app (customer storefront + admin back office)
with Arabic/RTL support, light/dark themes, and a Supabase-backed commerce
backend. Built feature-first with Clean Architecture and Cubit/BLoC.

[![CI](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/ci.yml/badge.svg)](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/ci.yml)
[![Android Release](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/android-release.yml/badge.svg)](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/android-release.yml)
[![Goldens](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/goldens.yml/badge.svg)](https://github.com/mostafasayed118/albatal-store-app/actions/workflows/goldens.yml)
![Tests](https://img.shields.io/badge/tests-2%2C352%20passing-brightgreen)
![Coverage](https://img.shields.io/badge/coverage-98.66%25-brightgreen)

## What the app does

- **Storefront:** catalog with server-side pagination, filters and facets;
  search with debounce and suggestions; product details with variants, metered
  cuts, reviews and related items; wishlist; cart with coupons; checkout with
  Cash on Delivery, Paymob card and manual InstaPay proof review.
- **Account:** email/password auth, Google OAuth, password reset, addresses,
  order history, status timeline, one-tap reorder, membership/wholesale tiers.
- **Admin:** dashboard, orders, inventory, catalog, images, variants, coupons,
  customers, reviews, wholesale prices, InstaPay queue and sales dashboard.
- **Platform:** English and Arabic with RTL, two themes, opt-in biometric lock,
  local notifications, deep links, and an encrypted local session store.

## Stack and architecture

Flutter 3.47.5 / Dart 3.13.4 · `flutter_bloc` (Cubit/BLoC) · `get_it` at the
composition root · `go_router` · Supabase (Auth, Postgres + RLS, Storage, Edge
Functions) · Paymob via WebView/Edge Functions · OneSignal/FCM push · Sentry
crash reporting · `flutter_secure_storage`.

Presentation depends only on domain interfaces; data adapters implement them.
GetIt is resolved only in the composition root. Failures travel as a sealed
`Result<T>`. See the [architecture diagram](docs/ARCHITECTURE.md) and the
[case study](docs/CASE_STUDY.md).

## Running locally

```bash
flutter pub get
flutter gen-l10n
flutter test                       # unit + widget (goldens skipped)
flutter test --coverage            # writes coverage/lcov.info
flutter test integration_test -d <device>   # five socket-free flows
```

Tests boot the real app with in-process fakes (`integration_test/support/fakes.dart`):
no socket, no Supabase, no staging. Live Supabase behavior is exercised only by
owner-run SQL proof scripts. See [docs/TESTING.md](docs/TESTING.md).

For a real backend run, create a gitignored local config from
`config/env.staging.json` and use `--dart-define-from-file`; never commit keys.

## Testing and verified numbers

| Metric | Value | Source |
|---|---|---|
| Unit + widget tests | **2,352 passed** | `docs/internal/PHASE8_REPORT.md` |
| Line coverage | **98.6583%** (LH 14,559 / LF 14,757; gate 98.6%) | `docs/internal/PHASE8_REPORT.md` |
| ARB parity | **en 642 / ar 642** (message keys, `@` metadata excluded) | measured from `l10n/app_en.arb` and `l10n/app_ar.arb` this run |
| End-to-end flows | **5** (all passing on Windows desktop) | `docs/TESTING.md`, `PHASE5/6_REPORT.md` |
| Golden cases / baselines | **4 cases / 4 Linux baselines** (Home only; 8 screens' goldens deleted per owner option B) | Phase 2 report (measured from `test/goldens/screen_goldens_test.dart`) |
| Admin `setState` data logic | **25 → 2 call sites** | `docs/internal/PHASE6_REPORT.md` |
| History scan | 133 refs, 822 commits, 0 secret-class hits | `docs/internal/HISTORY_SCAN_REPORT.md` |

## What is verified vs not yet verified

**Verified:** unit/widget tests and line coverage; `flutter analyze` and
`dart format`; ARB parity; five integration flows on Windows desktop; debug APK;
release packaging sizes and hashes; redacted git-history scan; on GitHub —
Goldens Verify ran **36 tests** against 36 Linux baselines at commit `ee9f1be`; after the owner's option-B deletion the expected count is **4 tests / 4 baselines** (Phase 2 report)
and the first **iOS build** (`flutter build ios --no-codesign --debug`) succeeded.

**NOT yet verified / failing:**
- Migrations **083 / 084 / 085** are written but **NOT applied** to any Supabase
  project — backend features behind them are not live.
- **Staging smoke remains UNKNOWN** (owner-only).
- CI is **not fully green**: `Deployment Readiness` failed (a fix is prepared in
  `fix/ci-deployment-readiness`; re-run pending) and `Android Release Build` was
  **cancelled** mid-build (re-run pending). All other CI jobs passed.
- `integration.yml` has never run on GitHub; emulator flows there are UNKNOWN.
- No real-device performance profile was captured.
- The Arabic invoice was inspected from a locally generated fake-order PDF,
  **never opened from staging**.

## Release artifacts

Release builds use per-ABI split, obfuscation with split debug info, and icon
tree-shaking. Measured locally (full SHA-256 in `docs/internal/PHASE8_REPORT.md`):

| ABI APK | Size |
|---|---|
| `app-armeabi-v7a-release.apk` | 25.58 MB |
| `app-arm64-v8a-release.apk` | 27.91 MB |
| `app-x86_64-release.apk` | 29.36 MB |

Debug symbol files stay under gitignored `build/symbols` and are never committed.
No Play Store size is claimed.

## Screenshots

Real renders of the running app are filed under `docs/screenshots/` and
`docs/media/`. Only files that actually exist are referenced here.

| Screen | Locale / theme | Form factor | Where |
|---|---|---|---|
| Home | English / light | phone | `docs/screenshots/home.png` (device render) |
| Categories | English / light | phone | `docs/screenshots/categories.png` (device render) |
| Home | English / light | phone 390×844 | `docs/media/home_en_light.png` |
| Home | Arabic (RTL) / dark | phone 390×844 | `docs/media/home_ar_dark.png` |
| Home | Arabic (RTL) / light | tablet 900×1200 | `docs/media/home_ar_tablet.png` |
| Catalog | English / light | phone 390×844 | `docs/media/catalog_en_light.png` |
| Cart | Arabic (RTL) / dark | phone 390×844 | `docs/media/cart_ar_dark.png` |
| Settings | English / dark | phone 390×844 | `docs/media/settings_en_dark.png` |
| Orders | English / light | phone 390×844 | `docs/media/orders_en_light.png` |
| Admin dashboard | English / light | phone 390×844 | `docs/media/admin_en_light.png` |

The `docs/media/` renders come from the real app widget tree captured by
`test/media/screenshot_capture_test.dart` with bundled fonts loaded. They are
portfolio screenshots, **not** golden baselines (which remain Linux-only and
0 committed). Capture method and limits are recorded in `PHASE9_REPORT.md`.

## Documentation

- [Architecture](docs/ARCHITECTURE.md) · [Case study](docs/CASE_STUDY.md)
- [Testing](docs/TESTING.md) · [CI](docs/CI.md)
- [Environments](docs/ENVIRONMENTS.md) · [Release readiness](docs/release-readiness.md)

## Sources

Every number above comes from one of: `docs/TESTING.md`,
`docs/internal/PHASE8_REPORT.md`, `docs/internal/PHASE6_REPORT.md`,
`docs/internal/HISTORY_SCAN_REPORT.md`, or a command run fresh in Phase 9
(recorded in `docs/internal/PHASE9_REPORT.md`). No user counts, downloads,
ratings, revenue, or performance claims are made.

## License

MIT © 2026 Mustafa Sayed — see [LICENSE](LICENSE).
