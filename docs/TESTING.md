# Testing — Al Batal Elite

This document is the source of truth for **how tests are run and what the
numbers mean**. Every claim here is reproducible with the commands shown.
The quality gates themselves live in [`.github/workflows/ci.yml`](../.github/workflows/ci.yml);
the golden pipeline in [`.github/workflows/goldens.yml`](../.github/workflows/goldens.yml);
the scheduled flows in [`.github/workflows/integration.yml`](../.github/workflows/integration.yml).

## Test pyramid

| Layer | Location | What it proves | How to run |
|---|---|---|---|
| Unit | `test/features/**`, `test/core/**` | Cubit branches, mappers, pricing/RPC contracts, security scrubbing | `flutter test` |
| Widget | `test/features/**`, `test/shared/**` | Screen composition, a11y, RTL, text-scaler 2.0, responsive | `flutter test` |
| Golden | `test/goldens/screen_goldens_test.dart` | Pixel-level screen snapshots, light/dark × en/ar | `flutter test --tags golden` |
| Flow (E2E) | `integration_test/*_flow.dart` | Five happy paths through the **real app + real cubits + real router** | `flutter test integration_test -d <device>` |
| SQL proof | `supabase/migrations/*.sql`, `scripts/diag_*.sql` | Schema/RLS behavior — **owner-run only** (never executed by the agent) | Supabase SQL editor (owner) |

A plain `flutter test` intentionally **skips goldens**: `dart_test.yaml`
registers the `golden` tag with `skip`, so the whole file is skipped (exit 0).
Pass `--tags golden --run-skipped` to opt in. Golden PNGs are
platform-sensitive and are generated on Linux CI, not on a Windows host.

## Running each layer

```bash
# Unit + widget ( goldens excluded by dart_test.yaml )
flutter test

# Unit + widget with coverage
flutter test --coverage

# Golden tests ( will fail until baselines exist )
flutter test --tags golden --run-skipped

# Golden tests, regenerate baselines ( run on Linux CI, not Windows )
flutter test --tags golden --run-skipped --update-goldens

# End-to-end flows on a connected device / desktop target
flutter test integration_test -d <device>

# One flow
flutter test integration_test/cart_to_checkout_flow.dart -d <device>

# Manual on-device smoke (existing helper, unchanged)
powershell -File scripts/run_device_smoke.ps1
```

`-d windows` works for local verification but the desktop debug connection is
flaky when several flows launch back-to-back. Run one flow per process, or
use an Android emulator. The scheduled CI job runs all five on a Pixel 5
emulator API 33.

## The five flows

| Flow | File | Journey |
|---|---|---|
| Browse & search | `integration_test/browse_and_search_flow.dart` | launch → categories → catalog → scroll → filter/search → product |
| Cart → checkout | `integration_test/cart_to_checkout_flow.dart` | metered cut → quantity → cart → checkout → fake COD success |
| Order lifecycle | `integration_test/order_lifecycle_flow.dart` | sign in → orders → cancel (confirm dialog) → shipped carrier + tracking copy |
| Auth & session | `integration_test/auth_session_flow.dart` | sign in → profile → sign out → previous user's data gone |
| Locale & RTL | `integration_test/locale_rtl_flow.dart` | en LTR → settings → Arabic RTL → back to English |

All flows boot the **real** `AlBatalApp` (real router, real cubits) with
`integration_test/support/fakes.dart`: every network-facing repository, the
analytics sink, payment gateway, push registration and share services are
swapped for in-process fakes. **No flow opens a socket** and no flow touches
Supabase, staging, or production.

## Golden inventory

One screen (Home) × two locales (en LTR, ar RTL) × two themes (light, dark) at
390×844. Per the owner's 2026-11-18 option-B ruling, the other eight screens'
goldens were deleted and those screens are verified on the Android emulator;
pixel-regression protection for them is gone by decision.

Goldens are generated on Linux CI only. The 4 remaining Linux baselines are
committed under `test/goldens/` (Home only; source: Phase 2 report measured
from `test/goldens/screen_goldens_test.dart`). No Windows-rendered golden is
committed. The `verify` job runs `flutter test --tags golden --run-skipped`
and previously passed 36 tests on GitHub (commit `ee9f1be`); the new expected
count is 4 tests, which has NOT been run on CI. Display screenshots under
`docs/media/` are a separate `screenshot`-tagged suite and are never run by
the Golden CI job.
No custom comparator is used — `matchesGoldenFile` compares pixels exactly.

## Coverage

`flutter test --coverage` writes `coverage/lcov.info`. Line coverage is the
sum of `LH` divided by the sum of `LF`. CI enforces a **95% floor** with
headroom under the measured value; the floor is a ratchet and must not be
lowered.

## What is NOT covered

- **Live database behavior** (RLS, RPCs, triggers, realtime) — no remote
  Supabase command is ever run by the agent. SQL proof scripts are owner-run.
- **Real-device behavior** (push, biometrics, camera, actual locale of the
  OS) — local flows run on Windows desktop or an emulator, not a phone.
- **iOS** — the project was developed on Windows. The first unsigned iOS build
  on GitHub succeeded (`flutter build ios --no-codesign --debug`), but iOS
  runtime/device behaviour is still not verified.
- **Web** — not a supported release target (WebView/Paymob/secure-storage
  dependencies).

## Metrics

Measured this phase with the commands in this document:

<!-- METRICS -->

## Migration state

No migrations were added in this phase. Migrations **083** (catalog
pagination), **084** (customer order cancel/tracking) and **085** (catalog
facets) remain **NOT APPLIED** — applying them is an owner-only action.
