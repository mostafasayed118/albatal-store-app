# Release Verdict: Al Batal Elite

- Date: 2026-12-08
- Master HEAD at decision time: `79aa066` (origin/master, 2026-12-07).
- Supersedes: `docs/RELEASE_GATE.md` (verdict GO, 2026-08-24) and `docs/DECISIONS.md` (verdict NO-GO, 2026-07-26). Those documents remain as history; this is the single current verdict.

## Decision: NO-GO for a public release tag

The product is in good shape and CI is green, but five owner-controlled gates are still open. Tagging a release now would ship without verified staging smoke, rotated credentials, or a verified live migration state.

## Evidence

| Item | Value | Source |
|---|---|---|
| Master HEAD | `79aa066` | `git ls-remote origin refs/heads/master` |
| Unit + widget tests | 2,579 passed, 1 skipped, 0 failed | full `flutter test --coverage --no-pub --concurrency=1` at `79aa066` |
| Line coverage | 97.3037% (LH 16,781 / LF 17,246), floor 95% | `coverage/lcov.info` from the same run |
| ARB parity | en 734 / ar 734 | `python scripts/check_ci_consistency.py` |
| Migrations in source | 94 files, 92 distinct numbers, highest 093, intentional gap 023 | file census + the same script |
| Migration state live | **UNVERIFIED** in this session | no access to live Supabase by rule |
| CI on master | Green at `0f3185a` (`47924961000`) and iOS Build (`47924960790`); run at `79aa066` is `47932901900` | `gh run list` |
| Scheduled E2E | Failing at emulator boot (`47819888727`) | `gh run view` |
| Open PRs | #81, #83 (both 2026-09-22, stale) | `gh pr list` |

## Open owner gates (each one blocks a tag)

1. Staging smoke on a real device has not been run (owner-only).
2. Rotation of the exposed staging service-role key and `sbp_` access token is pending (`docs/internal/OWNER_ACTIONS.md`).
3. Live migration state is not verified: the repo records 093 applied on staging and production (`STATE.md`), while an earlier handoff said 089/090 were not applied. Only the owner can confirm via the Supabase Management API.
4. Production auth settings are not confirmed from the repo, including email confirmation (`supabase/config.toml` is local only).
5. iOS runtime behavior is unverified. Only the unsigned compile build (green) is proven.

## What would flip this to GO

- Owner runs staging smoke on a device and records the result.
- Both credentials are rotated and the old values are confirmed rejected.
- Migration history on staging and production matches the repo source, verified live.
- Production auth settings are confirmed and documented.
- Paymob dashboard callback URLs are pointed at the live function and one sandbox transaction flips an order to paid.
- A new dated verdict is written with those evidence links.
