# Phase 7 — Security & History Scan (read-only)

**Branch:** `chore/history-scan` from `refactor/admin-cubits` tip `8bd5dd3`.
**No history rewrite, no force-push, no push, no ref deletion, no rotation.**
The repository has been PUBLIC, so assume everything ever committed is exposed.

## Executive summary

| Measure | Value |
|---|---|
| Scanner | `scripts/scan_history_secrets.py` (local, redacting). `gitleaks` **not installed** on this host. |
| Refs scanned | 133 (local branches, remote-tracking refs, tags, stash) |
| Commits scanned | 822 (`git rev-list --all --reflog`, deduplicated) |
| Blobs scanned | 6,304 unique blobs |
| Raw scanner rows | 123 (High 8 · Medium 38 · Low 72 · Info 5) |
| **Triaged severity** | **Critical 0 · High 0 · Medium 3 · Low 0 · Info 120** |

**No secret-class value was found in the git history.** No Supabase
service-role key, no `sbp_` token, no Paymob/Sentry/FCM/Google server key,
no OAuth client secret, no PEM private key, no `key.properties`, no tracked
keystore, and no JWT with `role=service_role`. The two JWT-shaped values in
history both decode locally to `role=anon` (public-by-design client config).

This proves only that **no strict-shaped secret was found by this scanner in
the scanned refs**. It does **not** prove that no secret was ever exposed: the
known notes about the staging service-role key and the `sbp_` token refer to a
**chat paste** (`docs/internal/STATE.md:193`, historical
`docs/internal/OWNER_ACTIONS.md:40-44`), which git cannot see or verify.

## Findings table (values redacted — no secret is printed)

| id | commit | path:line | category | severity | in HEAD? | still live? | rotation action |
|---|---|---|---|---|---|---|---|
| F-01 | ac69c54c91ca | `config/env.staging.json:3` | JWT, `role=anon` (hash `902d38e1fff3`) | Info | Yes | `UNKNOWN: owner must check provider` | None — anon key is public-by-design |
| F-02 | d50a18126ad2 | `config/env.staging.json:3` | JWT, `role=anon` (hash `9f47fa53ca8e`) | Info | Yes | `UNKNOWN` | None — anon key is public-by-design |
| F-03 | 84c27a88c6dd | `.qoder/repowiki/en/meta/repowiki-metadata.json:1` | DER/base64 blob (`MII****`), 3 occurrences | Medium | No | `UNKNOWN` | Confirm it is a certificate, not a keystore; untrack `.qoder/` |
| F-04 | 04706bc86ef9 (and 4 later commits) | `.env.example` | Sensitive filename — template, no values | Info | Yes | N/A | None — template only |
| F-05 | 52 commits | 59 SQL files (migrations, `supabase/tests/`, `scripts/`) | SQL `INSERT` with PII-like values (110 rows) | Info | Yes | N/A | None — all synthetic (see below) |

Deduplication: F-01/F-02 are 2 distinct JWT values (SHA-256 prefix only shown);
F-03 is 1 logical path with 3 base64 occurrences; F-04 is 1 path across 5
commits; F-05 is 110 rows across 59 paths, deduplicated to 1 class.

### Strict-count cross-check (counts only)

A second independent pass over all blobs counted literal markers:
`sbp_` 1,303 occurrences across 1,256 lines — **0** with token shape;
`sk_live_` 1 line — 0 with token shape; `AIza` 4 lines — 0 with token shape;
`BEGIN PRIVATE KEY` 2 lines — 0 with a PEM boundary. All are prose, regex
patterns, or test scaffolding, not credentials.

## Personal data and sensitive content

- **SQL test data:** 38 of 110 rows carried e-mail/phone-shaped values. Domains
  found: `example.com`, `test.com`, `staging-test.disposable`. Phone prefixes:
  `111`, `155`, `109`, `+20`. All are obviously synthetic test fixtures.
- **Commit authors:** 7 distinct author identities; 6 distinct e-mail domains:
  `users.noreply.github.com`, `local`, and one educational domain that looks
  like the owner's own identity. **0** third-party/personal-provider accounts.
  `OWNER DECISION`: whether to add a `.mailmap` going forward (recommended: not
  needed; historical commits cannot be changed without a rewrite).
- **Production identifiers:** the Supabase project ref in `supabase/config.toml`
  and the staging/anon URLs are tracked. These are **public-by-design client
  identifiers**, not secrets; no service-role credential was found alongside
  them. `OWNER DECISION`: whether to replace the literal ref with a build-time
  variable before public release (recommended: yes, low cost).

## Public-readiness classification of the working tree

1,404 tracked files. Top-level directories: `lib` (405), `test` (424),
`supabase` (164), `docs` (136), `scripts` (49), `android` (44), `ios` (41),
`macos` (28), `assets` (26), `windows` (18), `linux` (10), `.github` (7),
`web` (7), `delivery` (7), `integration_test` (6), `skills` (4), `config` (3),
`.cluster` (1), `.openclaw-attachments` (2).

| Path | Classification | Reason |
|---|---|---|
| `lib/`, `test/`, `integration_test/`, `l10n/`, `assets/`, `web/`, platform dirs, `pubspec.*` | KEEP-PUBLIC | Application source and generated platform scaffolding |
| `supabase/migrations/`, `supabase/functions/`, `supabase/tests/`, `supabase/config.toml` | KEEP-PUBLIC | Schema and Edge Functions; no secrets found. Config ref is public-by-design |
| `.github/workflows/` | KEEP-PUBLIC (with Task 4 patches) | CI definitions; no secret values |
| `docs/internal/` (18 files, incl. `STATE.md` 629 KB) | **MOVE-TO-PRIVATE** | Internal state, loop logs, rotation notes, analysis dumps |
| `docs/audit/`, `docs/evidence/`, `docs/proposals/`, `docs/legal-review-packet.md`, `docs/staging-*`, `docs/superpowers/` | **MOVE-TO-PRIVATE** | Audit/evidence/legal/staging drafts not meant for public review |
| `delivery/audit-2026-09-15/` | **MOVE-TO-PRIVATE** | Internal audit ledger and scores |
| `skills/`, `.cluster/`, `.openclaw-attachments/` | **REMOVE** | Agent/loop working files, not product assets |
| `scripts/_pkgL/` | **MOVE-TO-PRIVATE** | Ad-hoc package-L probe scripts referencing production |
| `scripts/deploy-staging.*`, `scripts/seed_demo_staging.mjs`, `docs/ENVIRONMENTS.md` | KEEP-PUBLIC (review) | Reference production procedures but contain no secret values |
| `docs/screenshots/`, `docs/evidence/**/*.png` | KEEP-PUBLIC (review) | 200 KB screenshots; visually inspected for PII — synthetic/sample content only |

Large files >200 KB: 3 fonts (727–856 KB), `docs/internal/STATE.md` (629 KB),
`scripts/run_all_migrations.sql` (534 KB), brand PNGs (217–578 KB), platform
app icons (271–286 KB), 2 smoke screenshots (200 KB). Fonts and icons are
KEEP-PUBLIC; `STATE.md` is MOVE-TO-PRIVATE.

### Unexecuted untrack command list (OWNER may run after decisions)

```bash
# MOVE-TO-PRIVATE — untrack only; files stay on disk
git rm --cached -r docs/internal docs/audit docs/evidence docs/proposals \
  docs/superpowers docs/staging_evidence_024.md docs/staging-acceptance-test-plan.md \
  docs/staging-verification.md docs/legal-review-packet.md delivery scripts/_pkgL

# REMOVE — agent working files
git rm --cached -r skills .cluster .openclaw-attachments

# .gitignore additions
cat >> .gitignore <<'EOF'
/docs/internal/
/docs/audit/
/docs/evidence/
/docs/proposals/
/docs/superpowers/
/docs/legal-review-packet.md
/delivery/
/scripts/_pkgL/
/skills/
/.cluster/
/.openclaw-attachments/
EOF
```

**Not run.** Untracking does not remove history; it only stops future exposure.

## CI/workflow security findings (patches proposed, NOT applied)

| id | file:line | finding | severity | proposed minimal patch |
|---|---|---|---|---|
| C-01 | `.github/workflows/android-release.yml:1-20` | No top-level `permissions:` block; jobs inherit repository default | Medium | Add `permissions: {contents: read}` at top level; keep the release job's `contents: write` (already at line 85) |
| C-02 | all 5 workflow files | Third-party actions pinned by tag (`@v4`, `@v2`, `@v1`), not immutable SHA | Low | Replace tag pins with full commit SHAs (owner to resolve SHAs; no network call made here) |
| C-03 | `android-release.yml:307`, `goldens.yml:73`, `daily-triage.yml:73` | Artifact uploads (AAB/APK, PNGs, triage report). No secret values found in these artifacts, but a future test log could leak | Low | Keep `if-no-files-found: error`; add `retention-days` (already present); review triage-report contents before publish |
| C-04 | `ci.yml:141` | `gitleaks-action@v2` on `pull_request` with `GITHUB_TOKEN`; fork PRs get read-only token, so safe | Info | No change needed; document in `docs/CI.md` |
| C-05 | all workflows | No `pull_request_target` used; no secret echoed; no `echo` of `${{ secrets.* }}` | Info | No change needed |

Minimal patch for C-01 (unapplied):

```diff
 name: Android Release
 
+permissions:
+  contents: read
+
 on:
   push:
     tags:
       - "v*"
```

## Remediation options (decision document)

**Option A — Keep history, rotate everything, untrack internal docs going
forward.** Steps: rotate the staging service-role key and `sbp_` token (and any
Paymob/Sentry/FCM keys ever placed in a file); confirm old values invalid;
make repo private; apply the untrack list above; add the C-01 patch; re-scan.
Risks: history still contains docs/screenshots and any *unknown* exposure;
rotation is the only thing that actually invalidates leaked credentials.
Cost: low; preserves all 822 commits and all CI history.

**Option B — Rewrite history with `git filter-repo`** to remove specific paths
or strings. Command template (NOT run):
`git filter-repo --path docs/internal --path delivery --invert-paths --force`.
Risks: breaks every existing clone, requires force-push, invalidates all commit
hashes and CI references, and GitHub may retain cached views unless the owner
contacts Support to purge them. Not justified by the evidence (no secret-class
hit).

**Option C — Fresh repository with one squashed initial commit** of the cleaned
tree. Steps: create empty private repo, copy the working tree without
`.git`, commit once, re-add secrets and collaborators. Risks: loses all
history, tags, and CI provenance; largest disruption. Zero residual exposure
from old commits.

**Recommendation: Option A.** The evidence found no secret-class value in
git; the two known credential exposures were chat pastes, which a git rewrite
would not fix at all. Rotation + visibility + untracking addresses the actual
risk with the least disruption. If the owner later learns a real secret *was*
committed, escalate to Option C (cleanest) rather than B.

## OWNER ACTION checklist

1. **Rotate now, by hand:** staging Supabase service-role key and the `sbp_`
   access token; confirm old values invalid. Also rotate Paymob / Sentry / FCM
   / Google keys if any were ever pasted into a file or chat.
2. **Make the repository private** (Settings → General → Danger Zone → Change
   visibility). This stops new exposure but does not undo past copies.
3. **Decide** A / B / C from the section above (recommendation: A).
4. Apply the Task 3 untrack list and the C-01 workflow patch when agreed.
5. Check provider dashboards for anomalous use of the exposed credentials.
6. Re-run this scanner after rotation and after untracking.
7. Cost note: private repos consume Actions minutes; keep the iOS job scoped
   and do not run the weekly integration workflow unnecessarily.

## Verification / no-change evidence

- Scanner: `scripts/scan_history_secrets.py` (this branch, committed once).
  Commands: `git for-each-ref`, `git rev-list --all --reflog`,
  `git cat-file --batch-check`, `git cat-file blob`, `git log --find-object`.
  No secret-bearing output was printed; all indicators are first-4-chars.
- `git reflog -5`: only `checkout` to this branch and earlier Phase 6 commits.
  No `rebase` on shared history, no `filter-repo`, no `push`, no ref deletion.
- `git status`: only this report and the scan script are new; the pre-existing
  untracked plan file remains untouched.
- `git ls-remote origin refs/heads/master` unchanged (`084ea303…`).
- Self-check: all 123 indicators matched the redaction format; no value longer
  than 4 characters was emitted.

## UNKNOWN

- Whether the exposed staging key / `sbp_` token have already been used by a
  third party — only the provider dashboards can answer.
- Whether `.qoder/` base64 blobs are certificates or keystores (no private-key
  marker; not in HEAD; from an agent-generated wiki file).
- Rotation status of any other credential.
- Staging smoke (still owner-only, after Phase 7).
