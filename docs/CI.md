# CI — Al Batal Elite

Source of truth: the workflow files under [`.github/workflows/`](../.github/workflows/).
Names below match the `name:` keys exactly — README badges use those names.

All third-party actions are pinned by **version tag** (matching the existing
workflows). No action could not be pinned. No workflow requires a new secret;
the ones that use secrets reference them only as `${{ secrets.NAME }}`.

## `CI` — `.github/workflows/ci.yml`

Triggers: `push` to `master`, `pull_request` targeting `master`. Concurrency
group `ci-${{ github.ref }}`, cancel-in-progress.

| Job | Trigger | Secrets | Expected runtime | What it does |
|---|---|---|---|---|
| `Setup & Cache` | Every run | none | ~30 s | checkout, Flutter 3.47.x, pub cache, `flutter pub get` |
| `Format & Analyze` | Every run | none | ~2 min | `dart format --output=none --set-exit-if-changed lib test integration_test`, `flutter analyze --no-pub` — fast-fail before tests |
| `Flutter Tests` | Every run | none | ~8 min | `flutter test --no-pub --coverage`, then **95% line-coverage floor** (fail with `::error::` message) |
| `Edge Function Tests` | Every run | none | ~1 min | `deno test --allow-net --allow-env --allow-read supabase/functions/` |
| `Secret Scan` | Every run | `GITHUB_TOKEN` | ~2 min | gitleaks full-history + high-risk pattern sweep |
| `Deployment Readiness` | after analyze/test/deno/secret-scan | none | ~1 min | deprecated functions gone, active functions + config + deploy manifests present, migration sequence consistency, `run_all_migrations.sql` freshness, ARB en/ar parity (`scripts/check_ci_consistency.py`) |
| `Android Release Build` | after analyze/test/secret-scan | `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` | ~10 min | signed release APK, package identity + non-debug signing checks, artifact upload; Gradle cache |

**Coverage floor** is 95% (headroom under the measured ~98.6%). It is a
ratchet: do not lower it.

**iOS note:** the `iOS Build Verification` job was moved to its own workflow
in Phase 9 Task 1 so it can use a real `on.<event>.paths:` filter; see the
`iOS Build` section below. This repository was developed on Windows, so the
first GitHub run remains the first proof that the iOS target compiles —
until then iOS compile status is `UNKNOWN`.

**Migration/ARB check** (`scripts/check_ci_consistency.py`, read-only, no
network): fails on duplicate migration numbers, missing/stale
`run_all_migrations.sql`, and unequal en/ar ARB key counts. The historical
gap at migration `023` is intentional and is not flagged.

## `Goldens` — `.github/workflows/goldens.yml`

Triggers: `push`/`pull_request` to `master` plus `workflow_dispatch`.

| Job | Trigger | Secrets | Expected runtime | What it does |
|---|---|---|---|---|
| `Verify Golden Screens` | PRs + master pushes | none | ~3 min | `flutter test --tags golden --run-skipped --no-pub` — **skipped with a notice** until PNG baselines are committed; gated on `test/goldens/*.png` existence |
| `Regenerate Golden Screens (Linux truth)` | `workflow_dispatch` only | none | ~3 min | `flutter test --tags golden --run-skipped --update-goldens` on Ubuntu; uploads `golden-baselines-linux` artifact for owner commit |

Windows-rendered goldens are **never** committed as the baseline.

## `Integration Flows` — `.github/workflows/integration.yml`

Triggers: weekly `schedule` (Mondays 03:00 UTC) and `workflow_dispatch`.
Deliberately **not** on every push.

| Job | Trigger | Secrets | Expected runtime | What it does |
|---|---|---|---|---|
| `Five Flows on Android Emulator` | weekly + manual | none | ~15 min | Pixel 5 / API 33 emulator, `flutter test integration_test -d emulator-5554 --reporter expanded`; Gradle cache; no network-facing repos or Supabase access |

## `Android Release` — `.github/workflows/android-release.yml`

Triggers: `push` tags `v*`, `workflow_dispatch` with a `tag` input. Uses the
same signing secrets as the CI release job. Documented here for completeness;
unchanged in this phase.

## `iOS Build` — `.github/workflows/ios-build.yml`

Triggers (Phase 9 Task 1): `push` and `pull_request` to `master`, both with
`paths:` = `ios/**`, `lib/**`, `l10n/**`, `pubspec.yaml`, `pubspec.lock`,
`.github/workflows/ios-build.yml`. Nothing else triggers it, which avoids
macOS runner minutes (~10x billing) on docs/test-only PRs.

| Job | Trigger | Secrets | Expected runtime | What it does |
|---|---|---|---|---|
| `iOS Build Verification` | path-filtered push/PR to `master` | none | ~8 min | `flutter build ios --no-codesign --debug` on `macos-latest` — compile only |

Live trigger behaviour is `UNKNOWN: verified on first GitHub run only`.

## `Daily Loop Triage` — `.github/workflows/daily-triage.yml`

Triggers: daily `schedule` (06:00 UTC) and `workflow_dispatch`. Unchanged in
this phase.

## README badges

Only these badges are present, each matching an existing workflow `name:`
and filename:

- `CI` → `ci.yml`
- `Android Release` → `android-release.yml`
- `Goldens` → `goldens.yml`

`Integration Flows` is scheduled/manual (no per-push status) so no badge is
added for it. Do not add badges for workflows that do not exist.
