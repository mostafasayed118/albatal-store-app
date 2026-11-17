# Phase 8 — Release readiness (Option A) report

**Branch:** `chore/release-readiness` from `chore/history-scan` tip `841ee28`.
**No push, no merge, no tag, no history rewrite, no remote Supabase command.**
Owner-approved Option A: keep history, rotate credentials, untrack internal
docs, harden CI. All rotations and the visibility change remain owner-only.

## Executive summary

| Area | Result |
|---|---|
| Phase 7 Mediums | 0 secret-class secrets; 1 DER/base64 blob downgraded to Info; summary/table discrepancy recorded |
| CI security | C-01 `permissions` patch applied verbatim; no `pull_request_target`, no secret echo |
| Untracking | 127 paths untracked with `git rm --cached` (files remain on disk); `.gitignore` updated |
| Release packaging | split-per-abi + obfuscation + icon tree-shaking; 3 APKs measured (25.58 / 27.91 / 29.36 MB) |
| Version | `1.0.0+1` verified; CHANGELOG 1.0.0 extended from phase reports only; **no tag created** |
| Store docs | DRAFT only; nothing submitted |
| Tests / coverage | PASS — 2,352 tests, 98.6583% line coverage (LH 14,559 / LF 14,757) |

All gates green; nothing pushed, merged or tagged. Migrations 083/084/085
remain UNAPPLIED to any Supabase project.

## Task 1 — Phase 7 Mediums closure

### 1.1 Enumeration and discrepancy

`docs/internal/HISTORY_SCAN_REPORT.md` executive summary says **Medium 3**, but
its findings table (lines 32–38) contains exactly **one** Medium row:

| id | commit | path | category |
|---|---|---|---|
| F-03 | `84c27a88c6dd` | `.qoder/repowiki/en/meta/repowiki-metadata.json:1` | DER/base64 blob, 3 occurrences |

**Finding (discrepancy):** the "3 Mediums" count is the **3 base64 occurrences**
of the single F-03 path, not three distinct Medium findings. The raw scanner
produced 38 `sql_dump_pii` rows at Medium severity, all triaged to Info
(synthetic fixtures) in the report. **No other Medium finding exists**; none was
invented. A separate CI finding C-01 (Medium) appears in the workflow table, not
the secret-findings table.

### 1.2 F-03 classification — header/magic bytes only

Method: extract `MII…` base64 candidates from the blob at `84c27a88c6dd`, decode
locally, inspect only magic bytes, declared DER structure and known OIDs. No
decoded value, key material, or blob content was printed.

| # | bytes | SHA-256 | magic | JKS magic | PKCS#12 OID | PEM armor | cert OIDs | top-level DER tags | detected type |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 1,096 | `7854af97dabeb435673c2688d28681896662673cb29b616e516ed8d71e8e9f89` | `30 82 37 64` | no | no | no | none | malformed (`0x4a`, giant length) | DER-like ASN.1 sequence, not a well-formed certificate |
| 2 | 598 | `b5e9f3c324cd90569460ae3ecdfe4876e50cc19f79b0fcd2089f9f38a8df6ea9` | `30 82 19 e0` | no | no | no | none | malformed (`0x8f`, giant length) | DER-like ASN.1 sequence, not a well-formed certificate |
| 3 | — | — | — | — | — | — | — | base64 decode error | invalid/truncated candidate |

### 1.3 Verdict

No JKS magic (`FEEDFEED`), no PKCS#12 authSafe OID, no PEM armor, no
certificate/private-key OID, and the top-level DER structure does not parse.
**OWNER DECISION:** downgrade F-03 from Medium to **Info** — it is not
identifiable as a private key or keystore from header/structure; retain an
`UNKNOWN` note that byte-level proof of "not a secret" is limited to these
markers. No STOP was triggered; no file was deleted or rewritten. Path is
untracked in Task 3.

### 1.4 Commit-count reconciliation

| Command | Output | Meaning |
|---|---|---|
| `git rev-list --count master` | 562 | master-only history (the ~562 previously quoted) |
| `git rev-list --count --all` | 785 | all local + remote-tracking refs + tags |
| `git rev-list --count --all --reflog` | 823 | includes reflog (Phase 7 measured 822 before later commits) |
| `git rev-list --count master..HEAD` | 41 | unpushed commits on this linear stack |

### 1.5 Second-pass scanner

`gitleaks --version` → not installed. `trufflehog --version` → not installed.
Nothing downloaded or installed. **UNKNOWN: no second scanner available.**
Coverage evidence is the pattern set of `scripts/scan_history_secrets.py`:
`sbp_[A-Za-z0-9]{20,}`, JWT `eyJ…`, `sk_live_`, `sk_test_`, `AIza…`,
`sntrys_`, `GOCSPX-`, PEM private-key header, PKCS#12/base64 marker, Sentry DSN,
high-entropy secret-named assignment; plus sensitive paths (`.env`, `key.properties`,
`*.jks`, `*.keystore`, `*.p12`, `*.pem`, `google-services.json`,
`GoogleService-Info.plist`) and SQL `INSERT` PII heuristics.

### 1.6 `config/env.staging.json` classification

Phase 7's public-readiness table does **not** explicitly list `config/`. By
analogy with `scripts/deploy-staging.*` (KEEP-PUBLIC review) and because the file
contains only `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SENTRY_DSN` and
`ONESIGNAL_APP_ID` (anon/public-by-design, no service-role), record
**KEEP-PUBLIC (review)**. `OWNER DECISION`: no anon-key rotation by the agent;
owner may move it to build-time variables before public release.

## Task 2 — CI security patch

Applied C-01 verbatim from `HISTORY_SCAN_REPORT.md` (commit `138fd44`, later
amended only in message wording by later task commits — workflow content unchanged).

| | `permissions:` block |
|---|---|
| Before | none at workflow level; jobs inherited repo default (release job had `contents: write`) |
| After | top-level `permissions: {contents: read}`; release job keeps `contents: write` |

Verification: YAML parsed with PyYAML; no `pull_request_target`; no
`echo … ${{ secrets.* }}`; no new action pins (existing `checkout@v4`,
`setup-java@v4`, `flutter-action@v2`, `upload-artifact@v4`, `download-artifact@v4`,
`softprops/action-gh-release@v2` unchanged — all tag-pinned, finding C-02 Low).

**Cost/trigger evidence (important discrepancy):**
`.github/workflows/integration.yml:7-10` = `schedule` (`cron: '0 3 * * 1'`) +
`workflow_dispatch`; no `push`/`pull_request` (manual/weekly confirmed).
`ci.yml` `ios-build` job at line 380 runs on **every PR and master push** — it is
**not** path-filtered by `on.pull_request.paths`; the scope note at lines 383-384
is a comment describing a superset, not a trigger filter. This was not changed
(Task 2.1 allows only the documented C-01 patch). `OWNER DECISION`: with private
repo Actions minutes and macOS billed ~10x, decide whether to add a real
`paths:` filter (a future workflow change, not this phase).

## Task 3 — Untracking verification (commit `eb7e150`)

Executed `git rm --cached -r` for exactly: `docs/internal`, `docs/audit`,
`docs/evidence`, `docs/proposals`, `docs/superpowers`, `docs/staging_evidence_024.md`,
`docs/staging-acceptance-test-plan.md`, `docs/staging-verification.md`,
`docs/legal-review-packet.md`, `delivery`, `scripts/_pkgL`, `skills`, `.cluster`,
`.openclaw-attachments`. Then appended the matching `.gitignore` entries with a
`Phase 7 / Option A` comment.

- 127 staged `D` entries; **0** under `lib/` or `test/`.
- Files still present on disk (`docs/internal/HISTORY_SCAN_REPORT.md` = True,
  `docs/audit`, `delivery`, `skills`, `scripts/_pkgL` all exist).
- `git ls-files` for each untracked path = 0; `git check-ignore -v` confirms the
  new ignore rules.
- No history rewrite; untracking only prevents future exposure.
- `config/` (3 files) and `scripts/deploy-staging.*` remain tracked per Task 1.6
  KEEP-PUBLIC (review). No path in 3.1 was still needed by a workflow — no
  `OWNER DECISION` required for that case.

## Task 4 — Release packaging (commit `d9bc99c`)

Source docs: `docs/AUDIT_REPORT.md` finding **A-25** (line 584) — "Add
`--obfuscate --split-debug-info`, re-enable icon shaking"; line 486 notes CI
uses `--no-tree-shake-icons`. The brief additionally names split-per-abi and
asset conversion as "T10" items; **no T10 packaging list exists in the cited
docs** — recorded as a source discrepancy, with the prompt treated as the
authority for split-per-abi and asset conversion.

- Asset conversion: already satisfied by `docs/IMAGE_ASSET_RULE.md` (SVG runtime
  images; only 4 approved brand PNGs bundled). No asset file changed.
- Icon tree-shaking: `--no-tree-shake-icons` removed from both release commands;
  build log confirms MaterialIcons font tree-shaken 1,645,184 → 17,268 bytes
  (99.0%).
- Obfuscation: `--obfuscate --split-debug-info=build/symbols`; 3 symbol files,
  15,185,388 bytes total, under `build/` which is gitignored — verified never
  committed.
- Split-per-abi: `--split-per-abi` on the APK command.

Build command: `flutter build apk --release --split-per-abi --obfuscate
--split-debug-info=build/symbols` → exit 0, `assembleRelease` 247.9 s.

| APK | Size (bytes / MB) | SHA-256 |
|---|---|---|
| `app-armeabi-v7a-release.apk` | 26,825,708 / 25.58 | `3176f5743b31ab18d32087eabf6acd0a9e81000fe7907bef364a18262bde218a` |
| `app-arm64-v8a-release.apk` | 29,264,668 / 27.91 | `78ffc8d090b28fb1cc72810bb5e0ae55430796f0512d8e0ed58abdae2ab6efbc` |
| `app-x86_64-release.apk` | 30,789,186 / 29.36 | `a07d4541b8b7d1b422cd1bcdb4478cd038e3892e8681c5e66487111210172c27` |

Baseline: no pre-T10 per-ABI measurement exists in the repo — size before T10
is `UNKNOWN`. Measured debug APK is 189.1 MB (whole-universal, not comparable
per-ABI). No Play Store size is claimed.
**Signing:** `android/key.properties` and a keystore already exist locally; the
build used that pre-existing Gradle signing config (v2 signing block present in
all 3 APKs). No signing value was read or written, no file was created or
committed, and whether it is the intended production keystore is `UNKNOWN —
OWNER DECISION`.

## Task 5 — Version 1.0.0 prep (commit `1d3be8e`)

- `pubspec.yaml:4` = `version: 1.0.0+1`; Android `versionName = flutter.versionName`,
  iOS `$(FLUTTER_BUILD_NAME)` / `$(FLUTTER_BUILD_NUMBER)`. No drift found; no
  fix commit needed.
- `CHANGELOG.md` `[1.0.0]` extended with Phase 5–8 items; every number traces to
  `docs/internal/PHASE{5,6}_REPORT.md` or `HISTORY_SCAN_REPORT.md`.
- **Tag-prep checklist (NOT executed):** tag name `v1.0.0` at the exact pushed tip
  commit; preconditions = owner credential rotation, repo private, 41 commits
  pushed, Goldens update workflow run + baselines committed, first iOS CI run
  green, staging smoke completed.

## Task 6 — Store submission draft (commit `429593a`)

`docs/internal/STORE_SUBMISSION_DRAFT.md` created (force-added because
`docs/internal/` is now ignored). DRAFT only: Data Safety answers from declared
permissions (`INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS`, `VIBRATE`,
`USE_BIOMETRIC`) and bundled SDKs (Supabase, Paymob, Sentry, OneSignal/FCM).
Sentry sentence states plainly that **no toggle exists**. Uncertain answers
marked `UNKNOWN — OWNER DECISION`. Nothing published or submitted.

## OWNER DECISION list

1. Downgrade F-03 to Info (recommended) — not a key/keystore by header evidence.
2. `config/env.staging.json` = KEEP-PUBLIC review; optionally move ref/URLs to
   build-time variables.
3. Do not rotate the anon key (agent cannot); owner handles all rotations.
4. Add a real `paths:` filter to the `ios-build` job to limit macOS 10x billing
   (not changed this phase).
5. Confirm the local signing config used for the measured APKs is the intended
   production keystore.
6. Confirm store privacy-policy URL, retention periods and audience.

## Verification (exact output)

| Gate | Command | Result |
|---|---|---|
| Analyze | `flutter analyze --no-pub` | exit 0 — No issues found (163.2 s) |
| Format | `dart format --output=none --set-exit-if-changed lib test` | exit 0 — 829 files, 0 changed (11.96 s) |
| Tests | `flutter test --coverage` | exit 0 — `+2352: All tests passed!` (23:27); golden suite skipped via `dart_test.yaml` |
| Coverage | `coverage/lcov.info` LF/LH | 98.6583% (LH 14,559 / LF 14,757) ≥ 98.6% gate |
| ARB / migrations | `python scripts/check_ci_consistency.py` | `ARB parity: en=632 ar=632`; `84 migrations validated`; artifact fresh |
| Debug APK | `flutter build apk --debug` | exit 0 — `app-debug.apk` built (127.1 s) |
| Release APK | `flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols` | exit 0 — 3 ABIs (table above) |
| Git state | `git status --short` | clean (only ignored/removed paths) |
| Git log | `git log --oneline -5` | `429593a, 1d3be8e, d9bc99c, eb7e150, 138fd44` |
| Unpushed | `git rev-list --count master..HEAD` | 46 |
| Remote | `git ls-remote origin refs/heads/master` | `084ea303…` unchanged — nothing pushed |

**Explicit statements:** no migrations added; **083, 084, 085 remain
UNAPPLIED** to any Supabase project. **Staging smoke remains UNKNOWN.**
No push, merge, or tag was performed.

## UNKNOWN

- Staging smoke (still owner-only).
- First GitHub iOS / integration workflow runs (nothing pushed).
- Performance/device results; real-device rendering.
- Whether any exposed credential was misused (provider dashboards only).
- Size before T10 (no baseline), and whether the local keystore is production.
