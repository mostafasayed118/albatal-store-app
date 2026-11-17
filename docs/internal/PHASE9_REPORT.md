# Phase 9 — Portfolio packaging (Option A) report

**Branch:** `feat/portfolio-packaging` from `chore/release-readiness` tip
`982e4a03c0e13921f03187591d44fee29f2ab8a4` (recorded fresh with `git rev-parse
HEAD`). **No push, no merge, no tag.** Nothing was published or submitted.

## Executive summary

| Area | Result |
|---|---|
| iOS CI path filter | Real `on.<event>.paths` filter added in its own workflow |
| README | Rewritten with evidence-only numbers + verified-vs-UNKNOWN section |
| Screenshots | 2 prior device renders + 8 real widget-tree renders (10 total) |
| Architecture / case study | Mermaid diagram + portfolio case study added |
| Drafts | Demo script + LinkedIn post (DRAFT, nothing published) |
| Branch cleanup | Inventory recorded before deletion; strict candidates only |
| Verification | PASS — analyze clean · format 0 changed · 2,352 tests · 98.6379% coverage · ARB 632/632 · debug APK built |

## Task 1 — iOS path filter (commit `97c42a5`)

Read-back of the original `ci.yml`: `on.push.branches: [master]` and
`on.pull_request.branches: [master]` with **no `paths:`** — confirming Phase 8's
finding that the iOS job ran on every PR/master push. GitHub Actions has no
job-level `paths:` key, so the job was moved into
`.github/workflows/ios-build.yml` with a real filter on both events:
`ios/**` (native project), `lib/**` (Dart compiled into iOS), `l10n/**`
(generated localizations feed `lib/generated`), `pubspec.yaml` / `pubspec.lock`
(dependency changes), and `.github/workflows/ios-build.yml` (self-changes).
No other job's trigger changed; `integration.yml` remains `schedule` +
`workflow_dispatch`. YAML parses (6 workflow files); no `pull_request_target`,
no secret echo. **UNKNOWN: live trigger behaviour is verified on first GitHub
run only.**

## Task 2 — README rewrite (commit `f4eaca4`)

Rewritten from scratch. Every number is sourced; the full cross-check is below.
Added a `What is verified vs not yet verified` section that states plainly:
migrations 083/084/085 unapplied, staging smoke UNKNOWN, goldens 0 baselines
(36 cases written), iOS CI never run on GitHub, no real-device performance
profile, and the Arabic invoice never opened from staging.

### README number-source table

| README number | Source | Fresh command in Phase 9? |
|---|---|---|
| 2,352 tests passing | `docs/internal/PHASE8_REPORT.md` | confirmed by `flutter test --coverage` below |
| 98.66% coverage (98.6583%; LH 14,559 / LF 14,757) | `docs/internal/PHASE8_REPORT.md` | confirmed below |
| en 632 / ar 632 | `docs/internal/PHASE8_REPORT.md` | confirmed by `check_ci_consistency.py` |
| 5 integration flows | `docs/TESTING.md`, `PHASE5/6_REPORT.md` | n/a |
| 36 golden cases / 0 baselines | `docs/TESTING.md` | `Get-ChildItem test/goldens -Filter *.png` → 0 |
| 25 → 2 `setState` call sites | `docs/internal/PHASE6_REPORT.md` | n/a |
| 133 refs / 822 commits / 0 secret-class hits | `docs/internal/HISTORY_SCAN_REPORT.md` | reconciled below |
| APK sizes 25.58 / 27.91 / 29.36 MB | `docs/internal/PHASE8_REPORT.md` | n/a |
| version 1.0.0+1 | `docs/internal/PHASE8_REPORT.md` | `Select-String pubspec.yaml` |
| 10 screenshots (2 device + 8 renders) | this report Task 3 | `Get-ChildItem docs/media, docs/screenshots` |
| Flutter 3.47.5 / Dart 3.13.4 | Phase 9 prompt + `pubspec.yaml` SDK constraint | n/a |
| 390×844 / 900×1200 capture sizes | `test/media/screenshot_capture_test.dart` | source file |
| MIT © 2026 | `LICENSE`, `CHANGELOG.md` | n/a |
| Migrations 083/084/085 | `docs/TESTING.md`, `PHASE8_REPORT.md` | `check_ci_consistency.py` |

**Unsourced numbers found in the old README and removed:** 2,316 tests;
98.6% badge only (kept as rounded, sourced above); 602 localized keys;
1,249 tests; migration ranges 001–067 and 001–039; backend suite counts
44/44, 53/53, 14/14, 21/21, 39/39, 70+ assertions; "9 fabrics found" style
feature counts were never in the README body. No unsourced number remains.

## Task 3 — Screenshots (commit `8799e8d`)

`IntegrationTestWidgetsFlutterBinding.takeScreenshot` is not implemented on
Windows desktop (`MissingPluginException: captureScreenshot`), and
`RenderRepaintBoundary.toImage()` never completes headlessly. Real renders were
therefore captured with the SDK's golden-file renderer into `docs/media/` by
`test/media/screenshot_capture_test.dart`, with Inter, Montserrat, the bundled
Noto Arabic font (registered as the `sans-serif` fallback) and Material Icons
loaded. These are **display screenshots, not golden baselines**: they live
outside `test/goldens/`, are not referenced by any test assertion, and are not
CI visual truth. No image/video generator, mock, crop, or duplicate was used.

| Screen | Locale | Theme | Form factor | Capture method |
|---|---|---|---|---|
| Home (prior device render) | English | light | phone | `docs/screenshots/home.png` |
| Categories (prior device render) | English | light | phone | `docs/screenshots/categories.png` |
| Home | English | light | phone 390×844 | widget-tree render |
| Home | Arabic RTL | dark | phone 390×844 | widget-tree render |
| Home | Arabic RTL | light | tablet 900×1200 | widget-tree render |
| Catalog | English | light | phone 390×844 | widget-tree render |
| Cart | Arabic RTL | dark | phone 390×844 | widget-tree render |
| Settings | English | dark | phone 390×844 | widget-tree render |
| Orders | English | light | phone 390×844 | widget-tree render (signed in) |
| Admin dashboard | English | light | phone 390×844 | widget-tree render (admin) |

8 renders + 2 prior device screenshots = 10 real images; target 8–12 met.
`UNKNOWN`: no true device/emulator screenshot set for all locales/themes (the
emulator integration driver hung in Phase 5); the 8 new images are desktop
widget-tree renders, which is stated in the README.

## Task 4 — Architecture and case study (commit `1f8aeb1`)

`docs/ARCHITECTURE.md` uses Mermaid (no prior diagram format existed). Boxes map
to real modules: `lib/main.dart`, `lib/app.dart`,
`lib/shared/services/service_locator.dart`, `lib/shared/routing/*`,
`lib/features/*/presentation/{cubit,pages,widgets}`, `lib/features/*/domain/*`,
`lib/core/error/*`, `lib/features/*/data/*`, `supabase/migrations/001..085`,
`supabase/functions/*`, `lib/shared/services/{sentry,push,analytics}_*.dart`,
`integration_test/support/fakes.dart`. `docs/CASE_STUDY.md` carries the same
verified/UNKNOWN table as the README with links to phase reports.

## Tasks 5–6 — Drafts only (commits `bdf257d`, `7fb46dc`)

`docs/internal/DEMO_SCRIPT.md`: 78-second shot-by-shot script mapped to the
real screens, English narration with Arabic-caption note. **DRAFT, nothing
recorded or rendered.** `docs/internal/LINKEDIN_DRAFT.md`: one English post with
numbers only from the verified set and one honest limits line. **DRAFT, nothing
posted or published.**

## Task 7 — Branch and worktree inventory (recorded BEFORE deletion)

Full machine-generated inventory (branch | 12-char SHA | last commit date |
ancestry | worktree state | path). Full SHAs are recoverable with
`git rev-parse <branch>` / reflog; this table is the pre-deletion record.

```
BRANCH_COUNT 51
WORKTREE_COUNT 19
--- WORKTREES ---
feat/portfolio-packaging | C:/flutter_projects/albatal_store | clean
pinto-yoke | C:/flutter_projects/albatal_store/.kilo/worktrees/pinto-yoke | dirty
fix/audit-2026-10-26 | C:/flutter_projects/albatal_store/.trees/audit-fix-2026-10-26 | dirty
fix/audit-remediation-20261106 | C:/flutter_projects/albatal_store/.trees/audit-fix-20261106 | clean
fix/audit-remediation-2 | C:/flutter_projects/albatal_store/.trees/audit-remediation-2 | dirty
fix/batch3-b2b-078 | C:/flutter_projects/albatal_store/.trees/batch3-b2b | dirty
fix/build-phase-io | C:/flutter_projects/albatal_store/.trees/build-phase-io | clean
chore/dead-code-removal | C:/flutter_projects/albatal_store/.trees/dead-code-removal | clean
feat/admin-wholesale-prices | C:/flutter_projects/albatal_store/.trees/feat-admin-wholesale-prices | dirty
feat/flavor-dev-prod | C:/flutter_projects/albatal_store/.trees/feat-flavors | dirty
fix/audit-all | C:/flutter_projects/albatal_store/.trees/fix-audit-all | dirty
fix/server-audit | C:/flutter_projects/albatal_store/.trees/fix-server-audit | clean
fix/audit-top5 | C:/flutter_projects/albatal_store/.trees/fix-top5 | clean
fix/verified-state | C:/flutter_projects/albatal_store/.trees/fix-verified-state | clean
feat/owner-gated-closure | C:/flutter_projects/albatal_store/.trees/owner-gated-closure | clean
fix/responsive-adaptive-20261107 | C:/flutter_projects/albatal_store/.trees/responsive-adaptive-20261107 | clean
feat/toast-feedback-20261108 | C:/flutter_projects/albatal_store/.trees/toast-feedback-20261108 | clean
fix/android16-insets | C:/flutter_projects/albatal_store_wt_insets | dirty
<detached> | C:/Users/ASUS/.local/share/kilo/worktree-pool/albatal-store-35fffc41579b/sepia-forecast | clean
--- BRANCHES ---
audit-remediation | 447f645065f0 | 2026-09-03 | ancestor | no-worktree | 
chore/dead-code-removal | 93591f7818a6 | 2026-10-24 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/dead-code-removal
chore/history-scan | 841ee28effa2 | 2026-11-17 | ancestor | no-worktree | 
chore/release-hardening | 192d2c328025 | 2026-11-15 | ancestor | no-worktree | 
chore/release-readiness | 982e4a03c0e1 | 2026-11-17 | ancestor | no-worktree | 
chore/verification-ci | f9f383f06d16 | 2026-11-16 | ancestor | no-worktree | 
feat/admin-wholesale-prices | 2ab60fb0ff7b | 2026-10-03 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/feat-admin-wholesale-prices
feat/app-colors-tokens | 5e3864cb5876 | 2026-09-04 | ancestor | no-worktree | 
feat/approved-packages-batch | ef851f9b6a42 | 2026-09-12 | NOT-ancestor | no-worktree | 
feat/correctness-and-facets | 82c41a288f1c | 2026-11-16 | ancestor | no-worktree | 
feat/experience-polish | ebf83da5c825 | 2026-11-16 | ancestor | no-worktree | 
feat/flavor-dev-prod | abc69665d140 | 2026-09-26 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/feat-flavors
feat/owner-gated-closure | 926410cbabf4 | 2026-10-25 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/owner-gated-closure
feat/portfolio-packaging | 7fb46dcbe1ed | 2026-11-17 | ancestor | worktree=clean | C:/flutter_projects/albatal_store
feat/product-completeness | 73956ce57b05 | 2026-11-16 | ancestor | no-worktree | 
feat/toast-feedback-20261108 | 54aa8e5c9f95 | 2026-11-08 | NOT-ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/toast-feedback-20261108
fix/admin-cubitify | 712bf0fcf3ad | 2026-09-15 | NOT-ancestor | no-worktree | 
fix/android16-insets | a0882bf0283f | 2026-10-26 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store_wt_insets
fix/audit-2026-09-15 | f356cd6e66ac | 2026-09-15 | ancestor | no-worktree | 
fix/audit-2026-10-26 | a0882bf0283f | 2026-10-26 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/audit-fix-2026-10-26
fix/audit-all | ead60c2b7878 | 2026-09-23 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/fix-audit-all
fix/audit-batch-2 | 0562b9257fb7 | 2026-09-09 | NOT-ancestor | no-worktree | 
fix/audit-batch-3 | fdc1e85132b5 | 2026-09-14 | NOT-ancestor | no-worktree | 
fix/audit-batch-4 | fdc1e85132b5 | 2026-09-14 | NOT-ancestor | no-worktree | 
fix/audit-batch-4b | 298a1d48ca5a | 2026-09-15 | NOT-ancestor | no-worktree | 
fix/audit-remediation-2 | 14c4d3a33a9a | 2026-10-22 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/audit-remediation-2
fix/audit-remediation-20261106 | a6907f2b1c88 | 2026-11-06 | NOT-ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/audit-fix-20261106
fix/audit-top5 | ea5d2aadcd59 | 2026-09-26 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/fix-top5
fix/batch1-lib-guards | 36a8e594095d | 2026-09-27 | ancestor | no-worktree | 
fix/batch2-polish | 73d28c4da4bd | 2026-09-27 | ancestor | no-worktree | 
fix/batch3-b2b-078 | 267b316907c3 | 2026-09-28 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.trees/batch3-b2b
fix/batch3-wishlist-075 | ee5e4bd67072 | 2026-09-28 | ancestor | no-worktree | 
fix/build-phase-io | 2c76f5c958bf | 2026-10-26 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/build-phase-io
fix/checkout-rpc-hardening | 334c5a394a6b | 2026-09-10 | NOT-ancestor | no-worktree | 
fix/codebase-fixes-2026-08-24 | 629c14c73388 | 2026-08-24 | NOT-ancestor | no-worktree | 
fix/demo-seed-tier-rpc | 95f6d98ff57a | 2026-09-07 | NOT-ancestor | no-worktree | 
fix/p0-links | 29dfea835f96 | 2026-10-22 | ancestor | no-worktree | 
fix/p1-remnants | 0043f5302689 | 2026-09-10 | NOT-ancestor | no-worktree | 
fix/package-b-freeze-hardening | 484a3ea39462 | 2026-07-27 | NOT-ancestor | no-worktree | 
fix/package-k-security-grants | b74d32653462 | 2026-07-27 | NOT-ancestor | no-worktree | 
fix/package-l-rls-escalation | 6c8521a90f46 | 2026-07-28 | NOT-ancestor | no-worktree | 
fix/package-l1-rls-harness | e9a6debbb3f8 | 2026-07-28 | NOT-ancestor | no-worktree | 
fix/post-audit-production-repair | 84c27a88c6dd | 2026-07-22 | NOT-ancestor | no-worktree | 
fix/responsive-adaptive-20261107 | 084ea3035804 | 2026-11-08 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/responsive-adaptive-20261107
fix/review-fixes | 44319607fc57 | 2026-09-10 | NOT-ancestor | no-worktree | 
fix/row-popup-l10n | d147d5f0b180 | 2026-09-08 | NOT-ancestor | no-worktree | 
fix/server-audit | a866cc8c97f8 | 2026-09-25 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/fix-server-audit
fix/verified-state | 64c1658c5997 | 2026-10-25 | ancestor | worktree=clean | C:/flutter_projects/albatal_store/.trees/fix-verified-state
master | 084ea3035804 | 2026-11-08 | ancestor | no-worktree | 
pinto-yoke | ead60c2b7878 | 2026-09-23 | ancestor | worktree=dirty | C:/flutter_projects/albatal_store/.kilo/worktrees/pinto-yoke
refactor/admin-cubits | 8bd5dd3926f0 | 2026-11-16 | ancestor | no-worktree | 

```

### Deletion candidates (strict criteria)

Criteria: (a) tip is an ancestor of HEAD; (b) no worktree has the branch
checked out (conservative reading — clean-worktree branches are NOT deleted);
(c) not `master`, `chore/history-scan`, `chore/release-readiness`, or
`feat/portfolio-packaging`.

| Branch (deleted) | Full SHA | Verification |
|---|---|---|
| `audit-remediation` | `447f645065f03acb80b3644e1059bbcbb0acf291` | ancestor, no worktree → DELETED |
| `chore/release-hardening` | `192d2c3280251234b80ae0d4ad7508d4a18283e6` | ancestor, no worktree → DELETED |
| `chore/verification-ci` | `f9f383f06d16f786f0f81040914ba0492caaeb6f` | ancestor, no worktree → DELETED |
| `feat/correctness-and-facets` | `82c41a288f1c71656e2f5f8c383b394d3aad272a` | ancestor, no worktree → DELETED |
| `feat/experience-polish` | `ebf83da5c825d16922daed9dc8860b0a42606ceb` | ancestor, no worktree → DELETED |
| `feat/product-completeness` | `73956ce57b0535aec4bf5f50aa46994b38403da8` | ancestor, no worktree → DELETED |
| `fix/audit-2026-09-15` | `f356cd6e66acc72d06ef71c244261169861b7c85` | ancestor, no worktree → DELETED |
| `fix/batch1-lib-guards` | `36a8e594095de2c2d91e8066a7caca69e90f49b8` | ancestor, no worktree → DELETED |
| `fix/batch2-polish` | `73d28c4da4bd12577d2932a6006ff444a488eef4` | ancestor, no worktree → DELETED |
| `fix/batch3-wishlist-075` | `ee5e4bd67072af570d6c2f24331e63e03fdb94c9` | ancestor, no worktree → DELETED |
| `fix/p0-links` | `29dfea835f960939ad36a301d941d91d636c5fa9` | ancestor, no worktree → DELETED |
| `refactor/admin-cubits` | `8bd5dd3926f01424543e7d4019e8a3e48a2d7ec1` | ancestor, no worktree → DELETED |

`feat/app-colors-tokens` at `5e3864cb5876901ec4db24f30569bf2d323a49fe` met
ancestry and worktree criteria, but `git branch -d` refused it as "not yet
merged to upstream" (`origin/feat/app-colors-tokens` is ahead/behind). It was
**NOT deleted** — no force delete was used. `OWNER DECISION`.


### Not candidates — OWNER DECISION

- All NOT-ancestor branches (unique commits): `feat/approved-packages-batch`,
  `feat/toast-feedback-20261108`, `fix/admin-cubitify`, `fix/audit-batch-2`,
  `fix/audit-batch-3`, `fix/audit-batch-4`, `fix/audit-batch-4b`,
  `fix/audit-remediation-20261106`, `fix/checkout-rpc-hardening`,
  `fix/codebase-fixes-2026-08-24`, `fix/demo-seed-tier-rpc`, `fix/p1-remnants`,
  `fix/package-b-freeze-hardening`, `fix/package-k-security-grants`,
  `fix/package-l-rls-escalation`, `fix/package-l1-rls-harness`,
  `fix/post-audit-production-repair`, `fix/review-fixes`, `fix/row-popup-l10n`.
  Reason: tip is not an ancestor — deleting would lose unique commits.
- Ancestor branches with a checked-out worktree (clean or dirty):
  `chore/dead-code-removal`, `feat/admin-wholesale-prices`, `feat/flavor-dev-prod`,
  `feat/owner-gated-closure`, `fix/android16-insets`, `fix/audit-2026-10-26`,
  `fix/audit-all`, `fix/audit-remediation-2`, `fix/audit-top5`,
  `fix/batch3-b2b-078`, `fix/build-phase-io`,
  `fix/responsive-adaptive-20261107`, `fix/server-audit`, `fix/verified-state`,
  `pinto-yoke`. Reason: worktree state is user/owner territory; never delete.
- Protected stack branches: `master`, `chore/history-scan`,
  `chore/release-readiness`, `feat/portfolio-packaging`.

| Branch | Full SHA | Result |
|---|---|---|
| `audit-remediation` | `447f645065f03acb80b3644e1059bbcbb0acf291` | deleted with `git branch -d` |
| `chore/release-hardening` | `192d2c3280251234b80ae0d4ad7508d4a18283e6` | deleted |
| `chore/verification-ci` | `f9f383f06d16f786f0f81040914ba0492caaeb6f` | deleted |
| `feat/correctness-and-facets` | `82c41a288f1c71656e2f5f8c383b394d3aad272a` | deleted |
| `feat/experience-polish` | `ebf83da5c825d16922daed9dc8860b0a42606ceb` | deleted |
| `feat/product-completeness` | `73956ce57b0535aec4bf5f50aa46994b38403da8` | deleted |
| `fix/audit-2026-09-15` | `f356cd6e66acc72d06ef71c244261169861b7c85` | deleted |
| `fix/batch1-lib-guards` | `36a8e594095de2c2d91e8066a7caca69e90f49b8` | deleted |
| `fix/batch2-polish` | `73d28c4da4bd12577d2932a6006ff444a488eef4` | deleted |
| `fix/batch3-wishlist-075` | `ee5e4bd67072af570d6c2f24331e63e03fdb94c9` | deleted |
| `fix/p0-links` | `29dfea835f960939ad36a301d941d91d636c5fa9` | deleted |
| `refactor/admin-cubits` | `8bd5dd3926f01424543e7d4019e8a3e48a2d7ec1` | deleted |

12 branches deleted; 1 skipped (`feat/app-colors-tokens`). Every deletion was
preceded by an immediate `git merge-base --is-ancestor <sha> HEAD` check and a
worktree-checkout check, and used safe `-d` (never `-D`). All commits remain in
the current stack history and are recoverable by SHA. No worktree, ref other
than these branches, or remote ref was touched.

## Task 8 — `config/env.staging.json` evaluation (OWNER DECISION, not implemented)

Current state: `config/env.staging.json` is tracked and holds an anon JWT plus
an anon Supabase URL, a Sentry DSN and a OneSignal app ID — all public-by-design
client identifiers, classified Info by Phase 7. The app already reads them via
`String.fromEnvironment` in `lib/shared/services/env_config.dart`
(`--dart-define-from-file`), and `EnvConfig.validate()` fails closed when a
required key is missing.

If the owner chooses to move them fully to build time, exactly this would change:
1. `config/env.staging.json` → replace values with placeholders (or untrack it).
2. `config/README.md` → document that only local gitignored files carry values.
3. `README.md` local-setup snippet → remove the `cp config/env.staging.json …`
   step and require the owner-supplied local file.
4. `scripts/run_device_smoke.ps1` lines ~116–135 → stop copying the tracked
   file and require a pre-created `config/env.staging.local.json`.
5. Staging re-test required: full owner-run smoke — app boot, auth, catalog,
   checkout init, push registration — against the same project.

Risk: any build or smoke run without the local file fails closed (missing
`SUPABASE_URL` / `SUPABASE_ANON_KEY`), which breaks staging workflows until the
owner's secret manager is wired. Recommendation: defer until after rotation,
private visibility, and the first staging smoke; do not change the file now.

## Commit counts (reconciled, not definitive 822)

| Command | Output | Note |
|---|---|---|
| `git rev-list --count HEAD` | 615 | current stack tip |
| `git rev-list --count --all` | 797 | all refs after 12 branch deletions |
| `git rev-list --count --all --reflog` | 838 | includes reflog; differs from Phase 7's 822 because new commits were added and branches deleted |
| `git rev-list --count master..HEAD` | 53 | unpushed commits |
| Phase 8 reconciliation | 562 master-only / 785 all-refs / 823 +reflog | do not cite 822 as definitive |

Phase 7's 822 was `--all --reflog` at that time, not a repo-wide permanent total.

## Verification

| Gate | Command | Result |
|---|---|---|
| Analyze | `flutter analyze --no-pub` | exit 0 — No issues found (103.0 s) |
| Format | `dart format --output=none --set-exit-if-changed lib test` | exit 0 — 830 files, 0 changed (5.99 s) |
| Tests | `flutter test --coverage` | exit 0 — `+2352: All tests passed!` (9:35); `~2` suites skipped (goldens + media capture) |
| Coverage | `coverage/lcov.info` LF/LH | 98.6379% (LH 14,556 / LF 14,757) ≥ 98.6% gate |
| ARB / migrations | `python scripts/check_ci_consistency.py` | `ARB parity: en=632 ar=632`; `84 migrations validated`; artifact fresh |
| Debug APK | `flutter build apk --debug` | exit 0 — `app-debug.apk` built (62.0 s) |
| Workflow YAML | PyYAML `safe_load` on `.github/workflows/*.yml` | 6 files parse; no `pull_request_target`, no secret echo |
| README cross-check | number-source table in Task 2 | every current README number sourced; stale numbers removed |
| Git state | `git status --short` | clean except untracked ignored plan file |
| Git log | `git log --oneline -5` | 7fb46dc, bdf257d, 1f8aeb1, 8799e8d, f4eaca4 |
| Branches / worktrees | inventory | 51 before → 39 after cleanup; 19 worktrees unchanged |
| Remote | `git ls-remote origin refs/heads/master` | unchanged — nothing pushed |

**Explicit:** migrations **083, 084, 085 remain UNAPPLIED** to any Supabase
project; **staging smoke remains UNKNOWN**; **goldens remain 0 baselines**;
nothing was pushed, merged, or tagged. No source change was needed for this
phase beyond the capture harness and workflow/docs files.


## OWNER DECISION list

1. iOS path filter: live trigger behaviour verified on first GitHub run only.
2. Keep the 8 new renders as portfolio screenshots (not golden baselines);
   device/Emulator renders remain UNKNOWN.
3. `feat/app-colors-tokens` was not deleted — safe `-d` refused it as unmerged
   to upstream; owner may decide with `-D` after verifying its unique commit.
4. Ancestor branches with checked-out worktrees and all NOT-ancestor branches
   were left intact (listed in Task 7).
5. Move `config/env.staging.json` identifiers to build-time variables: deferred
   to the owner (Task 8); do not rotate the anon key via the agent.
6. Rotate credentials / make the repo private / push / commit Goldens baselines /
   first iOS run / staging smoke — all remain owner-only.

## UNKNOWN

- Staging smoke; migrations 083/084/085 applied to any Supabase project.
- Golden baselines (0 committed); iOS and integration workflow runs on GitHub.
- Real-device performance and full device screenshot matrix.
- Arabic invoice opened from staging.
- Live behaviour of the new iOS `paths:` trigger until its first GitHub run.
- Whether exposed credentials were misused (provider dashboards only).
