# Changelog

All notable changes to Al Batal Elite are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- iOS privacy manifest (`ios/Runner/PrivacyInfo.xcprivacy`) with required-reason
  API declarations and collected-data categories.
- `NSPhotoLibraryUsageDescription` for InstaPay proof, review-photo, and admin
  product-image picking.
- `docs/ENVIRONMENTS.md` describing local, staging, and production separation and
  the safe staging deploy procedure.
- `docs/internal/OWNER_ACTIONS.md` credential-rotation checklist.
- MIT `LICENSE` and this changelog.

### Changed

- iOS bundle identifier is now `com.albatal.elite` (matching Android) in every
  build configuration, including `RunnerTests`.
- iOS display name and `CFBundleName` are now "Al Batal Elite".
- Staging deploy scripts require `STAGING_PROJECT_REF`, refuse the production
  ref, pass `--project-ref` explicitly, and default to a dry run. Mutating
  commands require `--confirm` / `-Confirm`.
- `supabase/config.toml` no longer tracks a project ref.
- Internal loop and release working notes moved from the repository root to
  `docs/internal/`.

### Security

- Added a tracked checklist for rotating the staging service-role key and the
  `sbp_` access token and for verifying the old values are rejected.
- Recorded a path/count-only secret scan baseline in
  `docs/internal/PHASE1_REPORT.md`.

## [1.0.0] - 2026-11-16

First production-candidate release.

### Added

- Analytics funnel events (`product_view`, `add_to_cart`, `screen_view`) with a
  persisted opt-out; server-side catalog pagination, search and facets;
  customer order cancellation with carrier/tracking and notifications.
- Correctness fixes from the reconciled remediation plan: cart cold-start
  hydration, sign-out PII reset, metered-stock CTA, stale admin detail,
  wishlist removal/resolution, recently-viewed strip, deep-link splash race,
  and the checkout payment-resume CTA.
- Five socket-free end-to-end flows (browse/search, cart→checkout, order
  lifecycle, auth/session, locale/RTL) and 36 tagged screen-golden cases
  (`docs/internal/PHASE5_REPORT.md`). Golden baselines are generated on Linux
  CI and are not committed from Windows.
- Admin cubits for categories, products, images, variants and product edit,
  plus an architecture guardrail test; `setState` data logic fell from 25 to 2
  call sites (`docs/internal/PHASE6_REPORT.md`).
- Full-history redacting secret scan and an Option A public-readiness plan
  (`docs/internal/HISTORY_SCAN_REPORT.md`).

### Changed

- Android launcher label, iOS display name and the in-app title are all
  "Al Batal Elite"; the app version is `1.0.0+1`.
- Verification suite grew to 2,352 passing tests at 98.64% line coverage
  (`docs/internal/PHASE6_REPORT.md`); CI coverage floor raised to 95% with an
  unsigned iOS build job and ARB/migration consistency gates
  (`docs/internal/PHASE5_REPORT.md`).
- Admin CRUD pages now render Cubit state instead of owning repository calls
  in `setState` (`docs/internal/PHASE6_REPORT.md`).
- Release build enables per-ABI APK split, obfuscation with split debug info,
  and icon tree-shaking (audit A-25; measured in `docs/internal/PHASE8_REPORT.md`).

### Notes

- Migrations 083/084/085 are local SQL files only and remain unapplied to any
  remote; the owner applies them before those backend features are live.
- Staging smoke and the first GitHub Actions iOS/integration runs were not
  executed by the agent and remain `UNKNOWN`.

## [0.1.0] - 2026-11-15

### Added

- Customer storefront: catalog, categories, search with debounce and history,
  filters, sorting, product details, variants, reviews, related products,
  wishlist, cart, coupons, checkout, order history, and one-tap reorder.
- Payments: Paymob card checkout through server-side Edge Functions, InstaPay
  transfer with proof upload and admin review, and Cash on Delivery.
- Authentication: email/password sign-up and sign-in, password reset, Google
  OAuth, email verification enforcement, encrypted session persistence, guest
  browsing, and opt-in biometric app lock.
- Customer account: profile, saved addresses, order history, membership tiers,
  wholesale pricing, and back-in-stock alerts.
- Admin: dashboard, order management, inventory, catalog, product images,
  variants, coupons, customers, reviews, wholesale price lists, InstaPay queue,
  and sales dashboard.
- Arabic and English localization with RTL support, light and dark themes, and a
  token-based design system.
- Supabase backend: 25 tables with row-level security, 10 Edge Functions,
  server-side checkout and payment verification, audit trails, and rate limits.
- Automated tests: 2,138 Flutter tests at 98.65% line coverage, Deno Edge
  Function tests, RLS/race/COD/Paymob verification scripts, and GitHub Actions
  CI with format, analyze, test, secret scan, and Android release jobs.
