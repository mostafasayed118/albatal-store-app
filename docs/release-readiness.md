# Release Readiness Checklist

Current verdict: **NO-GO for a public release tag**. Single decision record:
[RELEASE_VERDICT.md](RELEASE_VERDICT.md). Measured 2026-12-08 at master `79aa066`.

## Code quality

- [x] `flutter analyze`: clean on master (CI `Format & Analyze` job, run `47924961000` at `0f3185a`).
- [x] `dart format`: clean (same CI job).
- [x] Full suite: **2,579 passed, 1 skipped, 0 failed** at `79aa066`.
- [x] Line coverage: **97.3037%** (LH 16,781 / LF 17,246), above the CI 95% floor.
- [x] No hardcoded secrets in source. `.env*` and `config/env.*.local.json` are gitignored (proven with `git check-ignore`, values never read).
- [x] Clean Architecture boundary guard (`test/architecture/presentation_pages_no_data_test.dart`) passes; the only allowlist entry left is the documented `support` exception.

## Database

- [x] Repo source: 94 migration files, 92 distinct numbers, highest **093**, intentional gap 023.
- [ ] Live applied state verified. **UNVERIFIED in this session**: STATE records 093 applied on staging and production, an earlier handoff said 089/090 were not applied. Owner must confirm through the Supabase Management API.
- [x] Migration source for 093 is pushed to origin/master (`0f3185a`).
- [x] RLS policies and admin RPCs are covered by owner-run SQL proof scripts.

## Payments

- [x] Paymob server-side auth/order/payment-key via Edge Functions, HMAC webhook, idempotency.
- [x] Cash on Delivery, Paymob card, manual InstaPay proof review.
- [ ] Paymob dashboard callback URLs pointed at the live function and one sandbox transaction proven end to end (owner).

## Authentication

- [x] Email/password, Google OAuth, password reset, guest browsing, encrypted session at rest.
- [ ] Production auth settings confirmed from the dashboard, including email confirmation.

## Admin

- [x] 18 admin pages wired to Supabase RPCs and Edge Functions (orders, inventory, catalog, images, variants, coupons, customers, reviews, wholesale, InstaPay, sales, collections).

## Notifications

- [x] Order-event email/push pipeline and OneSignal client integration.
- [ ] Server-side restock notification for waiting customers (currently client-side only).

## Monitoring

- [x] Sentry crash reporting with PII scrubbing; analytics event sink with opt-out.

## Localization

- [x] en 734 / ar 734, RTL supported.

## Environment and documentation

- [x] Committed templates `config/env.staging.json` / `config/env.production.json`; local values stay gitignored.
- [x] Current docs: [RELEASE_VERDICT.md](RELEASE_VERDICT.md), [TESTING.md](TESTING.md), [CI.md](CI.md).
- [ ] Staging smoke on a real device (owner).
- [ ] Credential rotation: staging service-role key and `sbp_` token (`docs/internal/OWNER_ACTIONS.md`).

## Historical checklist

The 2026 release checklist (14 migrations, 22 test files, 260+ l10n keys) is preserved in git history and no longer describes the project.
