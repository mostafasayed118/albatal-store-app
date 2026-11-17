# Phase 10 — Post-push verification + Deployment Readiness fix

**Branch:** `fix/ci-deployment-readiness` from `master` tip
`4a8254fc78f26d75d92572bb5a09b20acee9c48e`. **No push, no merge, no tag.**
The owner pushes. All GitHub run outcomes below are from `gh run list/view`
executed this phase unless labelled "owner-reported".

## Executive summary

| Area | Result |
|---|---|
| Pushed-state verification | master == origin/master == `4a8254f`, clean tree |
| Goldens commit | `ee9f1be` = 36 Linux PNGs only, no Windows goldens |
| Tag fix | `4a8254f` decoupled `screenshot` from `golden` tag |
| Deployment Readiness failure | reproduced locally; fixed in `a469ffc`; positive + negative tests pass |
| Android Release cancellation | diagnosed read-only (no code change); re-run is owner's |
| README / TESTING refresh | post-push reality, CI not claimed green |
| Verification | PASS — analyze clean · format 0 · 2,352 tests · 98.6583% coverage · ARB 632/632 · debug APK built |

## Task 1 — Pushed state (read-only)

1.1 `git fetch origin` succeeded. `master` = `origin/master` = HEAD =
`4a8254fc78f26d75d92572bb5a09b20acee9c48e`, working tree clean.
`git log --oneline -5`: `4a8254f, ee9f1be, 8fae651, 7fb46dc, bdf257d`.

1.2 `git show --stat ee9f1be`: exactly **36** files, all
`test/goldens/*_{en,ar}_{light,dark}.png`; `git diff-tree --name-only` returned
36 paths and **0 non-PNG files**. `Get-ChildItem test/goldens -Filter *.png` = 36.
These are the Linux-generated baselines downloaded from the
`golden-baselines-linux` artifact; no Windows golden was committed (the
earlier Windows-rendered files were never committed — see `PHASE5_REPORT.md`).

1.3 Tag fix: `git log --all -- dart_test.yaml test/media/screenshot_capture_test.dart`
→ `4a8254f test(goldens): exclude display screenshots from golden CI verify`.
It changed `dart_test.yaml` (added a distinct `screenshot` skip tag) and
`test/media/screenshot_capture_test.dart` (`@Tags(['golden'])` →
`@Tags(['screenshot'])`), so the Golden CI verify no longer runs the 8 display
screenshots. This is the commit immediately preceding Goldens Verify success.

1.4 iOS trigger evidence (local only): `.github/workflows/ios-build.yml` triggers
on push/PR to `master` with `paths:` = `ios/**`, `lib/**`, `l10n/**`,
`pubspec.yaml`, `pubspec.lock`, workflow file. The three most recent pushes each
touched **0** of those paths individually (`8fae651`: docs only; `ee9f1be`:
goldens only; `4a8254f`: dart_test.yaml + media test). However the *first*
master push landed the entire 41-commit stack (`084ea303..8fae651`), which did
touch `ios/**`, `lib/**` and `pubspec.*`, so the path filter could have matched
on that push. **The actual triggering event is owner-verified on GitHub** — I
did not guess it. Locally I can only say the filter *could* have matched the
first stack push; a manual dispatch is also consistent. The successful iOS run
itself is confirmed by `gh run view` (owner-reproduced this phase):
`flutter build ios --no-codesign --debug` step succeeded.

## Task 2 — Deployment Readiness diagnosis (read-only)

2.1 `ci.yml` "Verify migration sequence" (lines 237-268) checks: 3-digit
migrations exist, no duplicate numbers, every migration has a
`-- MIGRATION:` marker in `scripts/run_all_migrations.sql`, and for each of 10
Edge Functions: its dir exists under `supabase/functions/`, `[functions.<fn>]`
is in `supabase/config.toml`, and the function name appears in three manifests:
`deploy-staging.sh`, `deploy-staging.ps1`, `deploy-staging.bat`. Runner:
`ubuntu-latest` (job `Deployment Readiness`, needs analyze/test/deno/secret-scan).

2.2 The `.bat` is a thin wrapper. Delegation line (verbatim, no secrets):
`powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%deploy-staging.ps1" %PS_ARGS%`
(line 38). It forwards `--confirm`/`--dry-run` and contains no function list.

2.3 Reproduction (exact function-list logic in a local script): output
`scripts/deploy-staging.bat is missing checkout`, exit 1. Confirmed
`.sh` has `checkout`=True, `.ps1`=True, `.bat`=False. This matches the GitHub
failure message exactly.

2.4 The CI check reads all three manifests as text on ubuntu; it does not
execute the `.bat`. Since the `.bat` intentionally delegates rather than
repeating the list, verifying a name list in it is the wrong assertion — the
correct invariant is "the wrapper still delegates to the .ps1".

## Task 3 — The fix (commit `a469ffc`)

3.1 The check now (a) checks the function-name list only in `deploy-staging.sh`
and `deploy-staging.ps1` (the two manifests that own it), and (b) adds a
delegation assertion that `deploy-staging.bat` still contains
`deploy-staging.ps1`, failing with
`deploy-staging.bat no longer delegates to deploy-staging.ps1` if not.

3.2 **REJECTED alternative (not done):** adding the 10 function names as
comments inside the `.bat`. That creates a second source of truth which will
drift from the `.ps1` list; the check would pass while reality changed — a
false-green. The delegation assertion keeps one source of truth.

3.3 Verification outputs:
- Positive (real manifests):
  `PASS: 10 functions in 2 manifests + .bat delegation asserted` (exit 0).
- Negative (temp copy with `checkout` removed from the `.ps1`):
  `...\p10-neg\scripts\deploy-staging.ps1 is missing checkout`, exit 1.
  Temp copy deleted; `git status` showed only `.github/workflows/ci.yml`
  modified before commit.
- YAML: `PyYAML safe_load` → 6 workflow files parse.
No other workflow/job changed; no trigger changes.

## Task 4 — Android Release cancellation (read-only, NO code change)

Observed: in CI run `44085092008` the job `Android Release Build` completed
steps 1-9 (`Verify signing secrets present`, `Decode keystore`,
`Create key.properties` all success — consistent with the owner's report) and
step 10 `Build release APK` ended `cancelled` after ~13 min; steps 11-13
skipped. The job itself has `needs: [analyze, test, secret-scan]` (all success)
and no per-job timeout. `ci.yml` has workflow-level
`concurrency: group ci-${{ github.ref }}, cancel-in-progress: true`.

Hypotheses ranked:
1. **Concurrency cancellation by a newer push** — strong for the *earlier*
   whole-run cancellations we observed (`44080845605` at `8fae651` and
   `44082668097` at `ee9f1be` both `cancelled` after subsequent pushes within
   ~15 min: `8fae651` 03:10, `ee9f1be` 14:23, `4a8254f` 14:38 +0200). For the
   final run `44085092008` (tip `4a8254f`) no newer push occurred during the
   run, so this does not fully explain that specific job cancellation.
2. **Runner/resource pressure** — plausible: the `Build release APK` step ran
  13 min while Golden Verify (36 app renders) and Flutter Tests ran in parallel
  on separate ubuntu runners; each job has its own VM, but GitHub can cancel
  jobs under capacity/infra pressure. No timeout was hit (default 360 min).
3. **Other** — e.g. manual cancellation or infra rerun: `gh run list --workflow
  'Android Release'` returned `[]` (no standalone release workflow run exists),
  so this was the `ci.yml` job, not a dispatch of `android-release.yml`.

Exact root cause: **UNKNOWN** (no cancellation annotation was printed). No
workflow file was changed for this; the owner re-runs the job alone. Step order
confirms signing checks/keystore/key.properties are pre-build (ci.yml lines
309+: Verify signing secrets present → Decode keystore → Create key.properties
→ Build release APK), matching the owner's report.

## Task 5 — README / TESTING refresh (commit `d9621c4`)

README "Testing and verified numbers": golden row changed from
`36 written / 0 baselines` → `36 cases / 36 Linux baselines` (source `ee9f1be`).
The verified-vs-not section now states: Goldens Verify passed 36 on GitHub;
first iOS build succeeded; CI is **not fully green** (Deployment Readiness
failed — fix pending re-run; Android Release cancelled — re-run pending);
migrations unapplied; staging smoke UNKNOWN; integration.yml never run on
GitHub; Arabic invoice never opened from staging. `docs/TESTING.md` golden
section now records 36 committed Linux baselines and the separate screenshot
tag; iOS section records the successful first build while keeping runtime
UNKNOWN. No other README claim changed.

### README number-source table

| README number | Source |
|---|---|
| 2,352 tests passed | `PHASE8_REPORT.md` (verified again by Phase 10 gate) |
| 98.6583% / 98.6379% coverage | `PHASE8_REPORT.md` / P10 gate |
| en 632 / ar 632 | P10 `check_ci_consistency.py` |
| 5 integration flows | `TESTING.md`, `PHASE5/6_REPORT.md` |
| 36 cases / 36 baselines | `TESTING.md`; commit `ee9f1be` |
| 25 → 2 `setState` | `PHASE6_REPORT.md` |
| history scan 133/822/0 | `HISTORY_SCAN_REPORT.md` |
| APK sizes 25.58/27.91/29.36 MB | `PHASE8_REPORT.md` |
| version 1.0.0+1 | `PHASE8_REPORT.md` |
| Goldens Verify 36 passed / iOS build success | GitHub run `44085092121` / `44080845302` (owner-reproduced with `gh run view`) |

## OWNER DECISION list

1. Re-run the fixed `Deployment Readiness` job (fix committed locally, not
   pushed). Agent never pushes — owner decides when to push `a469ffc`.
2. Re-run `Android Release Build` alone (after push) to distinguish infra
   cancellation from a real build fault; no workflow change made.
3. Rotation remains deferred (owner said keys are still needed) — do not rotate
   via agent; do not treat the credential check as done.
4. `config/env.staging.json` build-time move: still deferred (Phase 8/9).
5. `feat/app-colors-tokens` was force-deleted earlier only after proving zero
   unique commits; no further branch cleanup performed this phase.
6. Tag `v1.0.0` not created; preconditions (push fix, Deployment Readiness green,
   Android Release green, staging smoke) remain owner-gated.

## Verification

| Gate | Command | Result |
|---|---|---|
| Analyze | `flutter analyze --no-pub` | exit 0 — No issues found (122.1 s) |
| Format | `dart format --output=none --set-exit-if-changed lib test` | exit 0 — 830 files, 0 changed (6.72 s) |
| Tests | `flutter test --coverage` | exit 0 — `+2352: All tests passed!` (9:57) |
| Coverage | `coverage/lcov.info` LF/LH | 98.6583% (LH 14,559 / LF 14,757) ≥ 98.6%; did not drop |
| ARB / migrations | `python scripts/check_ci_consistency.py` | `ARB parity: en=632 ar=632`; 84 migrations validated |
| Debug APK | `flutter build apk --debug` | exit 0 — built in 82.4 s |
| Workflow YAML | PyYAML `safe_load` | 6 files parse |
| Git diff scope | `git diff --stat 4a8254f..HEAD` | ci.yml + README.md + TESTING.md + this report only |
| Git log | `git log --oneline -5` | d9621c4, a469ffc, 4a8254f, ee9f1be, 8fae651 |
| Branch | `git branch --show-current` | fix/ci-deployment-readiness |

**Explicit:** migrations **083, 084, 085 remain UNAPPLIED** to any Supabase
project; **staging smoke remains UNKNOWN**; nothing was pushed, merged or
tagged by the agent. All changes are local on `fix/ci-deployment-readiness`;
the owner pushes after review.


## UNKNOWN

- Staging smoke; migrations 083/084/085 applied to any Supabase project.
- Exact cause of the Android Release job cancellation (no annotation printed).
- Whether the iOS build was path-triggered or manual dispatch (owner-verified
  on GitHub, not inferable from local files).
- Real-device performance, full device screenshot matrix, integration.yml run.
- Arabic invoice opened from staging.
- Whether exposed credentials were misused (provider dashboards only).
