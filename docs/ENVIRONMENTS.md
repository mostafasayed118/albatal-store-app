# Environments and Safe Deployment

This project separates three environments. No environment value in this document
is a secret: secrets live in gitignored files or CI secret stores and are
referenced here by variable name only.

## Environment matrix

| Environment | Flutter config | Backend target | Secrets location | Deploy path |
|---|---|---|---|---|
| Local | `config/env.e2e.local.json` (local only) | Local Supabase stack (`supabase start`) | Local `.env` files, gitignored | None |
| Staging | `config/env.staging.json` (placeholder) + `config/env.staging.local.json` (gitignored) | Staging Supabase project | `.env.staging` (gitignored) and Supabase Edge Function secrets | `scripts/deploy-staging.sh` / `.ps1` |
| Production | `config/env.production.json` (placeholder) + `config/env.production.local.json` (gitignored) | Production Supabase project | GitHub Actions secrets + Supabase Edge Function secrets | `android-release.yml` and the owner release runbook |

## Project refs are not committed

`supabase/config.toml` intentionally contains a placeholder:

```toml
project_id = "REPLACE_WITH_LOCAL_PROJECT_REF"
```

The previous tracked value pointed at **production** while the file was labelled
"local + staging". That is why the deploy scripts now require an explicit ref.

To work locally, choose one of these:

1. **Per-command ref (recommended for remote commands):** pass
   `--project-ref <ref>` explicitly. Never use `--linked`.
2. **Local link metadata:** run `supabase link --project-ref <staging-ref>`.
   The CLI writes `supabase/.temp/project-ref`, which is gitignored. Do not
   commit it.
3. **Script environment variable:** export `STAGING_PROJECT_REF` before running
   the staging deploy scripts.

For `supabase start`, `project_id` is only the local stack label. Use a local
value such as `albatal-local` in your working copy and do not stage that change.
Never commit a staging or production ref into `config.toml`.

## Safe staging deployment

Dry run is the default. It prints every command and makes **no remote calls**.

```bash
# 1. Point at staging for this shell only (never commit the value)
export STAGING_PROJECT_REF=<staging-project-ref>

# 2. Review the plan
bash scripts/deploy-staging.sh

# 3. Apply only after reviewing
bash scripts/deploy-staging.sh --confirm
```

PowerShell equivalent:

```powershell
$env:STAGING_PROJECT_REF = "<staging-project-ref>"
powershell -File scripts/deploy-staging.ps1            # dry run
powershell -File scripts/deploy-staging.ps1 -Confirm   # apply
```

`scripts/deploy-staging.bat` is a thin wrapper over the PowerShell script and
accepts `--confirm` / `--dry-run`.

### Guardrails enforced by the scripts

- Abort when `STAGING_PROJECT_REF` is unset.
- Abort when the ref is not 20 lowercase alphanumeric characters.
- Abort when the ref equals `PRODUCTION_PROJECT_REF` (defaults to the known
  production ref; override with the environment variable if the project moves).
- Never run `supabase link`; never pass `--linked`.
- Pass `--project-ref` on every `db push`, `secrets list`, and
  `functions deploy` command.
- Require `--confirm` / `-Confirm` before any mutating command.
- Dry run does not invoke the Supabase CLI at all.

## Production deployment

Production is owner-gated and does not use the staging scripts. The release
workflow builds artifacts from `config/env.production.local.json` (created from
CI secrets) and the owner applies migrations with an explicit
`--project-ref <production-ref>` after a backup and a staging rehearsal. If a
command does not name the production ref explicitly, stop.

## What never goes in the repository

- `.env*` files except `.env.example`
- `.env.staging`, `.env.production`, `secrets-*.env`
- `config/env.*.local.json`
- `supabase/.temp/`
- keystores, `android/key.properties`
- any project ref, key, token, or password in docs, scripts, or CI YAML

## Related documents

- `docs/configuration.md` - build-time configuration
- `docs/secret-hygiene-runbook.md` - secret handling and rotation
- `docs/release-readiness.md` - release checklist
- `docs/internal/OWNER_ACTIONS.md` - outstanding owner rotations
