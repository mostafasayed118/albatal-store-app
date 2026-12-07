# Testing — Al Batal Elite

This document is the source of truth for **how tests are run and what the
numbers mean**. Every claim here is reproducible with the commands shown.
The quality gates themselves live in [`.github/workflows/ci.yml`](../.github/workflows/ci.yml);
the scheduled flows in [`.github/workflows/integration.yml`](../.github/workflows/integration.yml).
Golden/pixel tests were removed by owner decision (2026-11-19); visual checks
are Android-emulator screenshots in `docs/internal/phase2_screenshots/`.

## Test pyramid

| Layer | Location | What it proves | How to run |
|---|---|---|---|
| Unit | `test/features/**`, `test/core/**` | Cubit branches, mappers, pricing/RPC contracts, security scrubbing | `flutter test` |
| Widget | `test/features/**`, `test/shared/**` | Screen composition, a11y, RTL, text-scaler 2.0, responsive | `flutter test` |
| Flow (E2E) | `integration_test/*_flow.dart` | Five happy paths through the **real app + real cubits + real router** | `flutter test integration_test -d <device>` |
| SQL proof | `supabase/migrations/*.sql`, `scripts/diag_*.sql` | Schema/RLS behavior — **owner-run only** (never executed by the agent) | Supabase SQL editor (owner) |

## Running each layer

```bash
# Unit + widget
flutter test

# Unit + widget with coverage
flutter test --coverage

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

## Visual verification (no pixel goldens)

Owner decision 2026-11-19: all golden tests, including Home, were removed; no
baselines are regenerated. Pixel comparison proved unreliable because the
hosted runner image drifts on unpinned `ubuntu-latest` (Ubuntu 26.04.1 →
26.04.2 produced a 0.15% / 480 px diff on two Home goldens). Visual checks now
come from Android-emulator screenshots in `docs/internal/phase2_screenshots/`.
Display screenshots under `docs/media/` remain a separate `screenshot`-tagged
suite; they are portfolio assets, not test baselines.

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

Measured 2026-12-07 at `79aa066`:

- Full suite (`flutter test --coverage --no-pub --concurrency=1`): **2,579 passed, 1 skipped, 0 failed**.
- Line coverage: **97.3037%** (LH 16,781 / LF 17,246). CI floor is 95%.
- ARB parity: en 734 / ar 734 (`scripts/check_ci_consistency.py`).
- Focused set of the last merge (admin, auth, storefront, core, app, architecture, shared): 2,115 passed.
- Scheduled E2E on GitHub: failing at emulator boot, so the five flows are not currently proven in CI.

## Migration state

The repo source carries 94 migration files (92 distinct numbers, highest **093**, intentional gap at 023, historical stubs 61/62). The run ledger (`docs/internal/STATE.md`) records 083-089 applied to production on 2026-12-02, then 090-092 on 2026-12-03, and 093 on staging and production on 2026-12-07. Live state is owner-verified only: an earlier handoff claimed 089/090 were not applied. Do not treat repo text as proof of live state. See [RELEASE_VERDICT.md](RELEASE_VERDICT.md).
