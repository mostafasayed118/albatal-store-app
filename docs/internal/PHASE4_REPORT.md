# Phase 4 — Experience Polish

- **Date:** 2026-11-16
- **Branch:** `feat/experience-polish`
- **Base:** `82c41a2` (Phase 3 tip, `feat/correctness-and-facets`)
- **Scope:** identity/version consistency, responsive completion, device-locale
  defaults, localized RTL invoice PDF, and reduce-motion/accessibility
  coverage. No migrations were added; 083/084/085 remain **NOT APPLIED**.
- **Safety:** no remote Supabase command was executed and no secret was
  printed or committed. The staging smoke remains an owner-run gate.

## Task status

| Task | Status | Commits |
|---|---|---|
| 1. Identity and version consistency | Complete | `c334661` |
| 2. Responsive completion | Complete | `f27a0a8` |
| 3. Locale defaults | Complete | `078d9a7` |
| 4. Localized RTL invoice PDF | Complete | `9873a10` |
| 5. Reduce-motion and accessibility | Complete | `56a8275` |
| Verification | PASS | - |
| Report | Complete | this commit |

---

## Task 1 — Identity and version consistency

- Android `android:label`, iOS `CFBundleDisplayName`/`CFBundleName` and the
  in-app `MaterialApp.title` all read **Al Batal Elite**.
- `pubspec.yaml` version is `1.0.0+1`; `CHANGELOG.md` has a `1.0.0` section.
- The release workflow now fails a run whose tag does not match the pubspec
  version (v1.0.0 for 1.0.0+1).
- The empty, unreferenced `lib/core/helper/` directory was deleted;
  `.flutter-plugins-dependencies` remains ignored.
- Evidence (verbatim grep):
  - `pubspec.yaml: version: 1.0.0+1`
  - `AndroidManifest.xml: android:label="Al Batal Elite"`
  - `Info.plist: <string>Al Batal Elite</string>`
  - `app.dart: title: 'Al Batal Elite'`
  - `CHANGELOG.md: ## [1.0.0] - 2026-11-16`
  - `lib/core/helper exists: False`
  - `.gitignore plugin deps: True`
- Regression: `test/identity/app_identity_test.dart` (2 tests) failed before
  the change and passes after.

## Task 2 — Responsive completion

The four screens that still stretched edge-to-edge
(`cart_page.dart`, `profile_page.dart`, `forgot_password_page.dart`,
`order_success_page.dart`) now use the existing `ResponsiveScaffold` with its
1200dp cap. No parallel layout system was introduced and no visual design was
changed. Safe areas remain owned by `AppShell` (existing code), so no duplicate
`SafeArea` was added. Checkout's body was already capped; an experimental cap
around its bottom bar collapsed the body to zero height in a probe test, so
that change was reverted rather than shipped.

### Screen audit

| Screen | Sizes tested | Issues found | Fixed? |
|---|---|---|---|
| Cart | 390x844, 844x390, 600x960, 1000x800 + 2.0x en/ar | No `ResponsiveShell`/cap | Yes — `ResponsiveScaffold` |
| Profile | same | No cap | Yes — `ResponsiveScaffold` |
| Sign in | same | None (already `ResponsiveShell(maxWidth: 560)`) | N/A |
| Sign up | same | None (already capped) | N/A |
| Forgot password | same | No cap | Yes — `ResponsiveScaffold` |
| Order success | same | No cap (both empty and loaded branches) | Yes — `ResponsiveScaffold` |
| Checkout | same | Body already capped; bottom bar cap caused zero-height body in probe | Experiment reverted; no production regression |
| Orders | same | None (body already capped) | N/A |

48 widget tests assert, for each screen and surface: no overflow exception, a
shared responsive cap in the tree, a reachable primary action (visible or
scrollable into view), and ≥48dp icon tap targets. The 2.0 text-scale cases
run in both `Locale('en')` and `Locale('ar')`. The four cap regression tests
failed before the wrappers were added.

Helpers added: `test/helpers/responsive_probes.dart` (surface sizes,
reachability, tap targets) and `test/helpers/experience_harnesses.dart`
(minimal providers plus a seeded guest `AuthCubit` so page listeners do not
navigate away from the screen under test).

## Task 3 — Locale defaults

`AppLocale.fromDeviceLanguage` maps Arabic and English device language codes
(including regional forms such as `ar_EG`) to the app locale; unsupported or
missing codes keep English (`OWNER DECISION`). A saved preference always wins.
The device code is read by the composition root via `PlatformDispatcher` and
injected into `LocalSettingsRepository`, keeping the settings data layer
framework-free. Six tests cover device Arabic/English/unsupported, saved
overrides, persistence across a fresh repository, and the cubit exposing
`Locale('ar')`.

## Task 4 — Localized, RTL invoice PDF

`InvoicePdfBuilder` now takes `languageCode`, `dateLabel` and optional font
bytes. Arabic renders with page-level RTL direction, localized labels, an
intl-formatted date and an embedded Arabic font; English keeps the previous
Helvetica layout and copy. `AdminOrderDetailPage` reads the active locale and
loads the font through `rootBundle`. An Arabic build without font bytes throws
instead of silently producing empty glyph boxes.

- **Font license:** `assets/fonts/NotoSansArabic-Variable.ttf` from
  google/fonts (Noto Project Authors), SIL Open Font License 1.1. Full license
  text committed at `assets/fonts/OFL-NotoSansArabic.txt`; the license permits
  redistribution with this notice.
- `pdf` 3.13.1 ships bidi + Arabic substitution tables; with an Arabic-capable
  font it applies shaping. Visual glyph correctness is **not** asserted
  automatically — see the manual check below.
- Tests (4): localized label/RTL assertions, non-empty `%PDF-` bytes for both
  locales, and a long Arabic product name that must not throw.

**Manual check (owner/reviewer):** on a device or desktop viewer with the app
in Arabic, open an admin order with line items, tap the invoice action, and
confirm the PDF shows shaped RTL Arabic labels, the formatted date, and the
brand logo. This has **not** been performed here.

## Task 5 — Reduce motion and accessibility

- `SplashPage` reads `MediaQuery.disableAnimations` in
  `didChangeDependencies` (inherited widgets cannot be read in `initState`),
  finishes the logo animation instantly and skips the 350ms navigation delay.
- `StitchHeroCarousel` uses `jumpToPage` instead of a 300ms animation for dot
  taps when motion is reduced. The product gallery has no auto-advance to
  disable.
- Sign-in/sign-up password toggles carry the localized `passwordVisibility`
  tooltip (Flutter's Tooltip provides the semantics label); gallery images and
  dots carry explicit localized `Semantics` labels, and dots have stable keys.
- Tests (3): reduce-motion splash reaches `/home` after a 20ms pump; the
  gallery does not auto-advance and keeps slide one selected; localized
  password/gallery labels are present.

## Verification

| Gate | Result | Evidence |
|---|---|---|
| `flutter analyze` | PASS | `No issues found!` |
| `dart format --output=none --set-exit-if-changed lib test` | PASS | `0 changed (817 files)` |
| `flutter test --coverage` | PASS | `+2316: All tests passed!` |
| Coverage >= 98.6% | PASS | `LH=14433 LF=14635 PCT=98.62%` |
| ARB parity | PASS | `en=632 ar=632` |
| `flutter build apk --debug` | PASS | `√ Built build\app\outputs\flutter-apk\app-debug.apk` |
| Migrations added | PASS | none; unapplied remain 083, 084, 085 |

## OWNER DECISIONS

1. **Unsupported device locales fall back to English.** Arabic and English
   device locales are followed on first launch; a saved choice always wins.
   The owner's note offered an Arabic default for unsupported locales — the
   safer existing default was kept. Confirm if the target market needs Arabic.
2. **Sentry remains without a toggle** (Phase 3 decision 2). The owner asked
   for one sentence in the privacy policy; drafting/editing that policy is an
   owner action and was not done in this code task.
3. **Analytics sharing remains default ON** with the persisted toggle from
   Phase 3 (owner approved).
4. **Font redistribution:** Noto Sans Arabic (OFL 1.1) was added as an asset
   with its full license text committed, per the phase rule allowing fonts
   whose license permits redistribution.
5. **Carrier in the notification email, `search_suggestions` duplication and
   changed test pins remain as decided in Phase 3** (owner approvals 6–8).
6. **Deferred performance work stays deferred** (Phase 3 decision 9): T4–T9,
   T13, T14 need device evidence; T10 packaging returns in the release phase.
7. **Staging smoke is owner-run.** No remote command was executed here; the
   Phase 3/4 migrations remain unapplied.

## Residual risks / UNKNOWN

- **UNKNOWN: real-device visual checks.** No phone/tablet was used. Tablet
  layout, landscape, RTL rubbing and the 48dp touch floor were verified by
  widget tests with explicit surface sizes, not by eye on a device.
- **UNKNOWN: PDF visual correctness.** Bidi/shaping tables exist in `pdf`
  3.13.1 and the Arabic font is embedded, but glyph shaping and logo placement
  were not rendered/inspected. The manual check above is required.
- **UNKNOWN: staging SQL.** Migrations 083/084/085 and their proof scripts
  were not executed against Postgres. The owner's dry-run/apply/smoke steps
  remain outstanding.
- **UNKNOWN: full screen-reader walkthrough.** The new localized labels were
  asserted in widget tests; a TalkBack/VoiceOver pass was not performed.
- **Partially verified:** the reusable 48dp probe was applied to `IconButton`
  controls on the audited screens; other interactive widgets are verified as
  reachable but not all individually measured against 48dp.
- **No performance claim:** no frame/memory/battery profiling was run; the
  reduce-motion change is behavioral only.

## Files changed (summary)

- Task 1: `pubspec.yaml`, `android/app/src/main/AndroidManifest.xml`,
  `CHANGELOG.md`, `.github/workflows/android-release.yml`,
  `test/identity/app_identity_test.dart`.
- Task 2: `lib/features/storefront/presentation/pages/{cart_page,order_success_page}.dart`,
  `lib/features/auth/presentation/pages/{profile_page,forgot_password_page}.dart`,
  `test/features/experience/{responsive_caps_test,responsive_sweep_test}.dart`,
  `test/helpers/{responsive_probes,experience_harnesses}.dart`.
- Task 3: `lib/features/settings/domain/repositories/settings_repository.dart`,
  `lib/features/settings/data/local_settings_repository.dart`,
  `lib/shared/services/service_locator.dart`,
  `test/features/settings/data/locale_defaults_test.dart`.
- Task 4: `assets/fonts/{NotoSansArabic-Variable.ttf,OFL-NotoSansArabic.txt}`,
  `pubspec.yaml`,
  `lib/features/admin/domain/invoice/invoice_pdf_builder.dart`,
  `lib/features/admin/presentation/pages/admin_order_detail_page.dart`,
  `test/features/admin/domain/invoice_localization_test.dart`.
- Task 5: `lib/features/onboarding/presentation/pages/splash_page.dart`,
  `lib/features/storefront/presentation/widgets/image_gallery.dart`,
  `lib/shared/components/stitch/stitch_hero_carousel.dart`,
  `lib/features/auth/presentation/pages/{sign_in_page,sign_up_page}.dart`,
  ARB + generated l10n,
  `test/features/experience/reduce_motion_and_semantics_test.dart`.
- This report: `docs/internal/PHASE4_REPORT.md`.
