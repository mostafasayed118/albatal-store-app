# Phase 1 - Release Hardening Report

- **Date:** 2026-11-15
- **Branch:** `chore/release-hardening`
- **Base:** `084ea30` (`master`)
- **Scope:** iOS release identity, Supabase staging deploy safety, credential-rotation
  tracking, repository-root hygiene.
- **Out of scope:** features, architecture refactors, dependency upgrades, source
  code changes, pushes, merges, remote Supabase commands.
- **Safety:** no `supabase db push`, `supabase link`, `supabase functions deploy`,
  or `--linked` command was executed against a remote project. No secret value was
  printed or committed. `android/app/release-key.jks` and the signing config were
  not touched.

## Task status

| Task | Status | Commit | Main files |
|---|---|---|---|
| 1. iOS release identity | Complete | `5a9d964` | `ios/Runner/Info.plist`, `ios/Runner/PrivacyInfo.xcprivacy`, `ios/Runner.xcodeproj/project.pbxproj` |
| 2. Supabase config safety | Complete | `ac8738d` | `supabase/config.toml`, `scripts/deploy-staging.{sh,ps1,bat}`, `scripts/run_migrations.ps1`, `docs/ENVIRONMENTS.md`, `README.md` |
| 3. Credential-rotation tracking | Complete | `0b63096` | `docs/internal/OWNER_ACTIONS.md` (moved from root) |
| 4. Repo-root cleanup | Complete | `ceb12ca` | root docs -> `docs/internal/`, `LICENSE`, `CHANGELOG.md`, `.gitignore`, active references |
| Verification gates | See below | - | `flutter analyze`, `flutter test`, `flutter build apk --debug` |

---

## Task 1 - iOS release identity

### Changes

- Replaced every `com.example.albatalStore` in the Xcode project with
  `com.albatal.elite`, including the three `RunnerTests` configurations.
- Set `CFBundleDisplayName` and `CFBundleName` to `Al Batal Elite`.
- Added `NSPhotoLibraryUsageDescription`. All three image-picking flows use
  `ImageSource.gallery`: InstaPay proof (`instapay_instructions_page.dart:83`),
  review photos (`review_submit_sheet.dart:14-15`), and admin product images
  (`admin_image_manager_page.dart:23-24`). No camera flow exists, so
  `NSCameraUsageDescription` was intentionally not added.
- Added `ios/Runner/PrivacyInfo.xcprivacy` and registered it in four Xcode
  project sections: `PBXBuildFile`, `PBXFileReference`, the `Runner` group, and
  the `Runner` `PBXResourcesBuildPhase`.
- Arabic `InfoPlist.strings` was not added because the iOS project has only
  `Base.lproj` and no existing Arabic localization setup.

### Privacy-manifest reasoning

Required-reason APIs declared:

| API category | Reason | Why this app uses it |
|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1` | `shared_preferences` stores app-only settings, cart, wishlist, onboarding and recent-search state inside the app container. |
| `NSPrivacyAccessedAPICategoryFileTimestamp` | `C617.1` | `path_provider`, `pdf` and `printing` create and inspect CSV/PDF files inside the app container (invoice share, CSV export, temp files). |

No tracking is declared (`NSPrivacyTracking=false`, empty
`NSPrivacyTrackingDomains`). Collected-data categories cover account identity
(email, name, phone, user id), physical address, purchase history, photos,
other user content (reviews), product interaction analytics, and crash
diagnostics. No advertising or tracking purpose is declared.

### Evidence

```
PRODUCT_BUNDLE_IDENTIFIER = com.albatal.elite;            (2 build configs)
PRODUCT_BUNDLE_IDENTIFIER = com.albatal.elite.RunnerTests; (3 test configs)
PRODUCT_BUNDLE_IDENTIFIER = com.albatal.elite;            (1 project config)

rg -n "com\.example" ios  ->  NONE

CFBundleDisplayName  -> Al Batal Elite
CFBundleName         -> Al Batal Elite
NSPhotoLibraryUsageDescription -> present

PrivacyInfo.xcprivacy registered at pbxproj lines 19, 63, 124, 235
PrivacyInfo.xcprivacy XML parse -> OK
```

### Limitations

- **iOS build: UNKNOWN.** The host is Windows, so the Xcode project was
  validated by source inspection and XML parsing, not by compiling. The
  resources phase registration was verified textually.
- Real-device photo-library permission behavior was not tested.

---

## Task 2 - Supabase config safety (prod vs staging)

### Root cause

`supabase/config.toml` tracked the production project ref while the file was
labelled "local + staging". The staging scripts ran `supabase link` and then
`supabase db push --linked`, so the target was whichever project the CLI was
linked to. A linked production project would receive the push.

### Changes

- `supabase/config.toml`: replaced the tracked production ref with
  `REPLACE_WITH_LOCAL_PROJECT_REF` and documented the local override.
- `scripts/deploy-staging.sh`: requires `STAGING_PROJECT_REF`; aborts when it is
  unset, malformed, or equal to `PRODUCTION_PROJECT_REF`; never runs
  `supabase link`; passes `--project-ref` to `db push`, `secrets list`, and
  `functions deploy`; dry-run is the default; `--confirm` is required to apply.
- `scripts/deploy-staging.ps1`: same guard and dry-run behavior with
  `-Confirm` / `-DryRun`.
- `scripts/deploy-staging.bat`: thin wrapper over the hardened PowerShell
  script. It captures the script directory before `shift` (a Windows batch
  quirk that made `%~dp0` resolve to the caller's directory) and changes to the
  repository root before invoking the PS1.
- `scripts/run_migrations.ps1`: replaced `db push --linked` and
  `db query --linked` with explicit `--project-ref $ProjectRef`. The script
  still links explicitly with its required `-ProjectRef` parameter.
- `docs/ENVIRONMENTS.md`: environment matrix, project-ref handling, safe staging
  procedure, guardrails, and the "never commit" list.
- `README.md`: added `docs/ENVIRONMENTS.md` to the documentation index.

### Evidence

```
supabase/config.toml:18: project_id = "REPLACE_WITH_LOCAL_PROJECT_REF"

rg -- "--linked|supabase link" scripts/deploy-staging.*
  -> only comments in the safety contract; no functional occurrence

bash -n scripts/deploy-staging.sh -> OK
PowerShell parse of deploy-staging.ps1 -> OK
scripts\deploy-staging.bat --help -> usage, exit 0
scripts\deploy-staging.bat --bogus -> ERROR: unknown argument, exit 1

No env ref:
  ERROR: STAGING_PROJECT_REF is not set.

Production ref supplied:
  ERROR: STAGING_PROJECT_REF equals PRODUCTION_PROJECT_REF.
  Refusing to run staging deployment against production.

Dummy ref `abcdefghijklmnopqrst` (20 lowercase chars):
  Mode: DRY RUN (default). Re-run with -Confirm to apply.
  [dry-run] supabase db push --project-ref abcdefghijklmnopqrst
  [dry-run] supabase secrets list --project-ref abcdefghijklmnopqrst
  [dry-run] supabase functions deploy <name> --project-ref abcdefghijklmnopqrst
  Dry run complete. No remote changes were made.
```

The dry-run tests used a synthetic ref, never a real project. `--confirm` was
never executed.

### Limitations

- The shell script's dry-run was exercised under WSL with a synthetic ref; the
  PowerShell and batch paths were exercised directly. The two implementations
  share the same guards but are separate code.
- `PRODUCTION_PROJECT_REF` defaults to the known production ref (a public
  identifier, not a secret) for the comparison guard; it can be overridden by
  the environment variable.
- Actual remote deployment behavior (`db push`, `functions deploy`) was not
  executed by design.

---

## Task 3 - Credential-rotation tracking

### Checklist

`docs/internal/OWNER_ACTIONS.md` now opens with a release-hardening section:

- [ ] Rotate the staging service-role key.
- [ ] Revoke and reissue the `sbp_` access token.
- [ ] Confirm the old values are invalid.
- [ ] Record rotation date/operator (no values).
- [ ] Re-run the secret scan.

Exposure is referenced by path and line only:
`docs/internal/STATE.md:193` for the staging service-role key, and the
historical `OWNER_ACTIONS.md:40-44` for the `sbp_` token. No values are stored.

### Secret scan (paths and counts only)

Working tree, tracked files (`git grep`):

| Pattern | Files | Matches | Token-shaped matches |
|---|---:|---:|---:|
| `sbp_` | 3 | 30 | 0 |
| `service_role` | 79 | 292 | 0 |
| `eyJ` | 9 | 12 | 0 |
| `sk_` (identifier boundary) | 4 | 4 | 0 |
| `AIza` | 0 | 0 | 0 |

`sbp_` paths: `CHANGELOG.md`, `docs/internal/OWNER_ACTIONS.md`,
`docs/internal/STATE.md`.

`eyJ` paths: `.github/workflows/ci.yml`, `docs/audit/2026-09-15/01-rubric.md`,
`docs/audit/2026-09-15/patches/0004-*.patch`,
`docs/audit/2026-09-21/AL_BATAL_AUDIT_2026-09-21.md`,
`docs/audit/2026-09-21/sections/security.md`, `docs/internal/STATE.md`,
`docs/internal/report_1.md`, `docs/staging-acceptance-test-plan.md`,
`scripts/audit/run-audit.ps1`.

`sk_` paths: `docs/audit/2026-09-21/sections/security.md`,
`docs/evidence/eebcc4d/RELEASE_APK_PROOF.md`, `docs/internal/STATE.md`,
`docs/staging-acceptance-test-plan.md`.

`service_role` is distributed across 38 `supabase/` files, 31 `docs/` files,
8 `scripts/` files, `ACCEPTANCE.md`, and 1 `delivery/` file. It does **not**
appear in `lib/`.

Strict token-shaped patterns (`sbp_[A-Za-z0-9]{20,}`, full JWT,
`sk_live_`/`sk_test_`, `sk-<20+>`, `AIza<35>`): **0 matches in the working
tree**.

History, last 50 commits at the Task 3 commit: literal mentions `sbp_` 0,
`service_role` 1, `eyJ` 0, `sk_` 0, `AIza` 0; strict token-shaped matches 0.
Final-branch re-check of the last 50 commits (which now includes this phase's
commits and older commits entering the window): literal mentions `sbp_` 7,
`service_role` 3, `eyJ` 2, `sk_` 4, `AIza` 3; strict token-shaped matches **0**.
No matching line was printed.

### Limitations

- **Rotation status: UNKNOWN.** Rotation requires the owner and the provider
  dashboards; it cannot be completed from the repository. The old values remain
  potentially valid until the owner completes and records the checklist.
- History path attribution was not printed, because doing so would require
  echoing historical lines that may contain credential material. Only counts
  are reported for history.

---

## Task 4 - Repo-root cleanup

### Moves

Tracked files moved with `git mv` (history preserved):

| From | To |
|---|---|
| `STATE.md` | `docs/internal/STATE.md` |
| `OWNER_ACTIONS.md` | `docs/internal/OWNER_ACTIONS.md` |
| `LOOP.md` | `docs/internal/LOOP.md` |
| `loop-budget.md` | `docs/internal/loop-budget.md` |
| `loop-constraints.md` | `docs/internal/loop-constraints.md` |
| `loop-run-log.md` | `docs/internal/loop-run-log.md` |
| `report_1.md` | `docs/internal/report_1.md` |
| `analysis_before.txt` | `docs/internal/analysis_before.txt` |
| `FINAL_MOBILE_FIX_REPORT.md` | `docs/internal/FINAL_MOBILE_FIX_REPORT.md` |
| `DEVICE_E2E_REPORT.md` | `docs/internal/DEVICE_E2E_REPORT.md` |

Five local-only agent notes (`HEARTBEAT.md`, `IDENTITY.md`, `SOUL.md`,
`TOOLS.md`, `USER.md`) were never tracked. They were moved to `docs/internal/`
and their `.git/info/exclude` entries were updated so they remain local-only and
ignored. This local-only move is not part of the commit.

Root now contains only project-level files: `README.md`, `AGENTS.md`,
`DESIGN.md`, `INSTRUCTIONS.md`, `DATA_POLICY.md`, `ACCEPTANCE.md`, `LICENSE`,
`CHANGELOG.md`, and build/config files.

### Reference updates

Updated active references in `AGENTS.md`, `opencode.json`, `skills/loop-*`,
`skills/dependency-sweeper`, `DATA_POLICY.md`, `docs/RELEASE_GATE.md`,
`docs/RELEASE_SIGNOFF.md`, `docs/packages-proposal.md`,
`docs/proposals/2026-09-13-rate-limit-and-password-floor.md`,
`docs/staging-acceptance-test-plan.md`, and the demo-seed script comments.

```
rg "STATE.md|LOOP.md|loop-budget.md|loop-constraints.md|OWNER_ACTIONS.md"
  over AGENTS.md, DATA_POLICY.md, README.md, opencode.json, skills,
  current docs, .github, scripts
  -> no non-docs/internal reference remains

rg "]\(...STATE.md|...LOOP.md|...OWNER_ACTIONS.md..."
  -> NO MARKDOWN LINKS TO MOVED ROOT FILES
```

Dated audit/evidence/delivery records still mention the old paths. They are
historical records and were deliberately not rewritten.

### License and changelog

- `LICENSE`: MIT, copyright (c) 2026 Mustafa Sayed.
- `CHANGELOG.md`: Keep a Changelog format with `Unreleased` (this phase) and
  `0.1.0 - 2026-11-15` (existing product).
- `README.md` license section updated from "Private" to MIT.

### .gitignore and repository hygiene

Added/confirmed: `.kilo/`, `.superpowers/`, `.trees/`, `build/`, `.env`,
`.env.*`, `secrets-*.env`, `android/key.properties`, `*.jks`,
`.flutter-plugins-dependencies`.

- `android/app/release-key.jks` is **not tracked** (`git ls-files` empty), so no
  untracking action was required.
- `.flutter-plugins-dependencies` was tracked generated output; it was untracked
  and is now ignored.

### Evidence

```
git ls-files (root, after cleanup):
.env.example  .gitignore  .gitleaks.toml  .mcp.json  .metadata
ACCEPTANCE.md  AGENTS.md  CHANGELOG.md  DATA_POLICY.md  DESIGN.md
INSTRUCTIONS.md  LICENSE  README.md  analysis_options.yaml  deno.lock
l10n.yaml  opencode.json  pubspec.lock  pubspec.yaml

git ls-files android/app/release-key.jks -> empty (not tracked)
git status --porcelain -> only pre-existing untracked plan + the audit report,
  both handled below
```

### Limitations / owner decisions

- The pre-existing untracked plan
  `docs/superpowers/plans/2026-10-27-performance-bug-remediation.md` was left
  untouched. It was present before this phase and is not this phase's work.
- Historical audit/evidence documents still cite the old root paths by name.
  Updating dated records would alter audit evidence, so they were left as-is.

---

## Verification

| Gate | Result | Evidence |
|---|---|---|
| `flutter analyze` | Pass | `No issues found! (ran in 122.4s)` |
| `flutter test` | Pass | `05:25 +2138: All tests passed!` (2,138 / 2,138) |
| `flutter build apk --debug` | Pass | `√ Built build\app\outputs\flutter-apk\app-debug.apk` (48.5 s, 230.1 MB debug) |
| Code/dependency diff | Pass | `git diff --stat 084ea30..HEAD -- lib test pubspec.yaml pubspec.lock android` is empty |
| Commit shape | Pass | 4 task commits + 1 docs report commit; no push/merge |
| Working tree | Pass | Clean except the pre-existing untracked plan `docs/superpowers/plans/2026-10-27-performance-bug-remediation.md`, which was left untouched |

### Commit list

```
5a9d964 fix(ios): set production bundle id and privacy metadata
ac8738d fix(deploy): require explicit staging ref and confirmation
0b63096 docs(security): track credential rotations and scan history
ceb12ca chore(repo): move internal docs and add license/changelog
```

A fifth docs commit adds this report and the independent audit report
(`docs/AUDIT_REPORT.md`) as supporting documentation. It changes no source
code. The audit report was not modified.

---

## OWNER DECISIONS

1. **MIT license vs previous private notice.** `README.md` previously said
   "Private - not for redistribution". This phase added the MIT license because
   the task explicitly requested it, and updated the README to match. The owner
   must confirm the relicense before the repository is made public.
2. **Arabic iOS app name.** No `ar.lproj/InfoPlist.strings` was added because the
   iOS project has only `Base.lproj`. If the iOS home-screen name should be
   Arabic, the owner must approve adding an Arabic localization.
3. **Historical references.** Dated audit, evidence, and delivery records still
   name the old root paths. They were not rewritten because they are historical
   evidence. The owner may request a bulk rewrite if desired.
4. **Pre-existing untracked plan.** `docs/superpowers/plans/2026-10-27-performance-bug-remediation.md`
   remains untracked and untouched. The owner decides whether to commit or
   ignore it.
5. **Local-only agent notes.** `HEARTBEAT.md`, `IDENTITY.md`, `SOUL.md`,
   `TOOLS.md`, and `USER.md` were moved to `docs/internal/` but remain untracked
   and locally excluded. The owner decides whether to track, keep ignoring, or
   delete them.
6. **Production ref default.** The deploy guards use the known production ref as
   the default `PRODUCTION_PROJECT_REF` for comparison. It is a public project
   identifier, not a secret. The owner can override it if the project moves.

## UNKNOWN / not verified

- **iOS build:** UNKNOWN. Not compiled (Windows host). The project file,
  plists, privacy manifest, and resource registration were validated statically.
- **Real-device photo permission:** UNKNOWN. Not tested on an iPhone.
- **Credential rotation:** UNKNOWN. Requires owner action in provider dashboards.
- **Remote staging deploy:** UNKNOWN by design. No remote command was executed.
- **Release build/signing:** UNKNOWN. Only the debug APK is verified in this
  phase; the release keystore was not touched.
- **Secret history path attribution:** counts only; paths for historical matches
  were not printed to avoid echoing potential credential material.

## Deviations / notes

- The PowerShell, batch, and `run_migrations.ps1` deploy paths were hardened in
  addition to the requested `deploy-staging.sh`, so a sibling script cannot
  reintroduce the `--linked` risk.
- A batch-wrapper bug (`shift` mutating `%0`, causing `%~dp0` to resolve to the
  caller's directory) was found during verification and folded into the Task 2
  commit via autosquash. The wrapper now runs from both the repository root and
  `scripts/`.
- `.flutter-plugins-dependencies` was untracked as generated output; it is not a
  source or signing artifact.
- No `lib/`, `test/`, `pubspec.yaml`, `pubspec.lock`, or `android/` changes were
  made.
- `docs/AUDIT_REPORT.md` was committed as supporting documentation in the final
  docs commit; its contents were not modified.
