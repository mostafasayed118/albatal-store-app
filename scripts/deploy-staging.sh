#!/usr/bin/env bash
# ============================================================
# Al Batal Elite - Staging Deployment Script
#
# SAFETY CONTRACT
#   - Dry run is the default. Nothing is pushed without --confirm.
#   - The target ref MUST come from STAGING_PROJECT_REF.
#   - The script refuses the placeholder, malformed refs, and the
#     production ref. It never runs `supabase link` and never passes
#     --linked, so a linked production project cannot be inherited.
#   - This script does not read or print secret values.
#
# See docs/ENVIRONMENTS.md for the full environment model.
# ============================================================

set -euo pipefail

DRY_RUN=1

usage() {
    cat <<'EOF'
Usage: scripts/deploy-staging.sh [--confirm] [--dry-run]

  --dry-run   Print every command without executing it (default).
  --confirm   Apply migrations and deploy Edge Functions to staging.

Required environment:
  STAGING_PROJECT_REF   Staging Supabase project ref (20 lowercase chars).

Optional environment:
  PRODUCTION_PROJECT_REF  Production ref used for the safety comparison.
EOF
}

for arg in "$@"; do
    case "$arg" in
        --confirm) DRY_RUN=0 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "ERROR: unknown argument: $arg"
            usage
            exit 1
            ;;
    esac
done

STAGING_PROJECT_REF="${STAGING_PROJECT_REF:-}"
PRODUCTION_PROJECT_REF="${PRODUCTION_PROJECT_REF:-alxwvyflasewslinufqe}"

if [ -z "$STAGING_PROJECT_REF" ]; then
    echo "ERROR: STAGING_PROJECT_REF is not set."
    echo "   Export the staging project ref locally before running this script:"
    echo "   export STAGING_PROJECT_REF=<staging-ref>"
    echo "   Never commit the value. See docs/ENVIRONMENTS.md."
    exit 1
fi

if [ "$STAGING_PROJECT_REF" = "$PRODUCTION_PROJECT_REF" ]; then
    echo "ERROR: STAGING_PROJECT_REF equals PRODUCTION_PROJECT_REF."
    echo "   Refusing to run staging deployment against production."
    exit 1
fi

if ! printf '%s' "$STAGING_PROJECT_REF" | grep -Eq '^[a-z0-9]{20}$'; then
    echo "ERROR: STAGING_PROJECT_REF is not a valid Supabase project ref."
    echo "   Expected 20 lowercase letters/digits. Placeholders are rejected."
    exit 1
fi

if ! command -v supabase &> /dev/null; then
    echo "ERROR: Supabase CLI not found. Install it first:"
    echo "   npm install -g supabase"
    exit 1
fi

if [ ! -f .env.staging ]; then
    echo "ERROR: .env.staging not found. Create it from .env.example"
    exit 1
fi

PROJECT_FLAG=(--project-ref "$STAGING_PROJECT_REF")

run_cmd() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '[dry-run]'
        printf ' %q' "$@"
        printf '\n'
        return 0
    fi
    "$@"
}

echo "Al Batal Elite - Staging Deployment"
echo "======================================="
echo "Target project ref: $STAGING_PROJECT_REF"
if [ "$DRY_RUN" -eq 1 ]; then
    echo "Mode: DRY RUN (default). Re-run with --confirm to apply."
else
    echo "Mode: APPLY (--confirm provided)."
fi
echo ""

echo "Applying migrations..."
run_cmd supabase db push "${PROJECT_FLAG[@]}"

echo "Verifying required Edge Function secrets..."
if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] supabase secrets list ${PROJECT_FLAG[*]}"
else
    SECRETS_OUTPUT=$(supabase secrets list "${PROJECT_FLAG[@]}" 2>&1) || {
        echo "ERROR: unable to list Edge Function secrets"
        exit 1
    }
    for secret in \
        CORS_ALLOWED_ORIGINS \
        PAYMOB_API_KEY \
        PAYMOB_INTEGRATION_ID \
        PAYMOB_HMAC_SECRET \
        PAYMOB_IFRAME_ID \
        SCHEDULER_SECRET \
        NOTIFICATIONS_INTERNAL_KEY \
        PUSH_ORDER_STATUS_INTERNAL_KEY \
        INSTAPAY_MERCHANT_ADDRESS \
        OCR_SPACE_API_KEY; do
        if ! printf '%s\n' "$SECRETS_OUTPUT" | grep -Eq "(^|[[:space:]])${secret}([[:space:]]|$)"; then
            echo "ERROR: missing required Edge Function secret: $secret"
            exit 1
        fi
    done
fi

echo "Deploying Edge Functions..."
ACTIVE_FUNCTIONS=(
    "checkout"
    "paymob-initiate"
    "paymob-callback"
    "cancel-expired-orders"
    "send-order-notification"
    "push-order-status"
    "delete-account"
    "instapay-initiate"
    "instapay-submit-proof"
    "instapay-review"
    "ocr-instapay-proof"
)

for funcname in "${ACTIVE_FUNCTIONS[@]}"; do
    echo "   Deploying: $funcname"
    run_cmd supabase functions deploy "$funcname" "${PROJECT_FLAG[@]}"
done

echo ""
if [ "$DRY_RUN" -eq 1 ]; then
    echo "Dry run complete. No remote changes were made."
else
    echo "Deployment complete."
fi
echo ""
echo "Deployed functions (target: $STAGING_PROJECT_REF):"
for funcname in "${ACTIVE_FUNCTIONS[@]}"; do
    echo "  - $funcname"
done
echo ""
echo "Deprecated functions enforced by CI deploy-check job."
echo ""
echo "Next steps:"
echo "1. Undeploy removed functions: supabase functions delete <name> --project-ref \$STAGING_PROJECT_REF"
echo "2. Verify Edge Function secrets remain configured in Supabase dashboard"
echo "3. Update .env.staging with your project URL and anon key"
echo "4. Run: flutter run"
echo "5. Execute verify_rls.sql in SQL Editor"
echo "6. Complete docs/acceptance-checklist.md"
