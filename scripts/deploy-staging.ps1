# Al Batal Elite - Staging Deployment (PowerShell)
#
# SAFETY CONTRACT
#   - Dry run is the default. Nothing is pushed without -Confirm.
#   - The target ref MUST come from STAGING_PROJECT_REF.
#   - The script refuses the placeholder, malformed refs, and the
#     production ref. It never runs `supabase link` and never passes
#     --linked, so a linked production project cannot be inherited.
#   - This script does not read or print secret values.
#
# See docs/ENVIRONMENTS.md for the full environment model.

param(
    [switch]$Confirm,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command supabase -ErrorAction SilentlyContinue)) {
    Write-Host "ERROR: Supabase CLI not found. Install: npm install -g supabase" -ForegroundColor Red
    exit 1
}

$stagingRef = $env:STAGING_PROJECT_REF
if ([string]::IsNullOrWhiteSpace($stagingRef)) {
    Write-Host "ERROR: STAGING_PROJECT_REF is not set." -ForegroundColor Red
    Write-Host "   Set it locally before running this script:" -ForegroundColor Red
    Write-Host "   `$env:STAGING_PROJECT_REF = '<staging-ref>'" -ForegroundColor Red
    Write-Host "   Never commit the value. See docs/ENVIRONMENTS.md." -ForegroundColor Red
    exit 1
}

$productionRef = $env:PRODUCTION_PROJECT_REF
if ([string]::IsNullOrWhiteSpace($productionRef)) {
    $productionRef = "alxwvyflasewslinufqe"
}

if ($stagingRef -eq $productionRef) {
    Write-Host "ERROR: STAGING_PROJECT_REF equals the production ref." -ForegroundColor Red
    Write-Host "   Refusing to run staging deployment against production." -ForegroundColor Red
    exit 1
}

if ($stagingRef -notmatch "^[a-z0-9]{20}$") {
    Write-Host "ERROR: STAGING_PROJECT_REF is not a valid Supabase project ref." -ForegroundColor Red
    Write-Host "   Expected 20 lowercase letters/digits. Placeholders are rejected." -ForegroundColor Red
    exit 1
}

if (-not (Test-Path ".env.staging")) {
    Write-Host "ERROR: .env.staging not found. Copy .env.example to .env.staging" -ForegroundColor Red
    exit 1
}

$isDryRun = $true
if ($Confirm) {
    $isDryRun = $false
}
if ($DryRun) {
    $isDryRun = $true
}

function Invoke-Supabase {
    param([string[]]$CliArgs)
    if ($isDryRun) {
        Write-Host ("[dry-run] supabase " + ($CliArgs -join " "))
        return
    }
    & supabase @CliArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Supabase command failed (exit $LASTEXITCODE): supabase $($CliArgs -join ' ')"
    }
}

Write-Host "=======================================" -ForegroundColor Cyan
Write-Host " Al Batal Elite - Staging Deployment" -ForegroundColor Cyan
Write-Host "=======================================" -ForegroundColor Cyan
Write-Host "Target project ref: $stagingRef"
if ($isDryRun) {
    Write-Host "Mode: DRY RUN (default). Re-run with -Confirm to apply." -ForegroundColor Yellow
} else {
    Write-Host "Mode: APPLY (-Confirm provided)." -ForegroundColor Yellow
}

Write-Host "`n[1/3] Applying migrations..." -ForegroundColor Yellow
Invoke-Supabase @("db", "push", "--project-ref", $stagingRef)

Write-Host "`n[2/3] Verifying Edge Function secrets..." -ForegroundColor Yellow
$requiredSecrets = @(
    "CORS_ALLOWED_ORIGINS",
    "PAYMOB_API_KEY",
    "PAYMOB_INTEGRATION_ID",
    "PAYMOB_HMAC_SECRET",
    "PAYMOB_IFRAME_ID",
    "SCHEDULER_SECRET",
    "NOTIFICATIONS_INTERNAL_KEY",
    "PUSH_ORDER_STATUS_INTERNAL_KEY",
    "INSTAPAY_MERCHANT_ADDRESS",
    "OCR_SPACE_API_KEY"
)

if ($isDryRun) {
    Write-Host "[dry-run] supabase secrets list --project-ref $stagingRef"
} else {
    $secretsOutput = (& supabase secrets list --project-ref $stagingRef 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to list Edge Function secrets."
    }
    $missingSecrets = @($requiredSecrets | Where-Object {
        $secretsOutput -notmatch "(?m)(^|\s)$([regex]::Escape($_))(\s|$)"
    })
    if ($missingSecrets.Count -gt 0) {
        throw "Missing required Edge Function secrets: $($missingSecrets -join ', ')"
    }
}

Write-Host "`n[3/3] Deploying Edge Functions..." -ForegroundColor Yellow
$functions = @(
    "checkout",
    "paymob-initiate",
    "paymob-callback",
    "cancel-expired-orders",
    "send-order-notification",
    "push-order-status",
    "delete-account",
    "instapay-initiate",
    "instapay-submit-proof",
    "instapay-review"
"ocr-instapay-proof"
)

foreach ($func in $functions) {
    Write-Host "   Deploying: $func" -ForegroundColor Gray
    Invoke-Supabase @("functions", "deploy", $func, "--project-ref", $stagingRef)
}

Write-Host ""
if ($isDryRun) {
    Write-Host "Dry run complete. No remote changes were made." -ForegroundColor Green
} else {
    Write-Host "Deployment complete." -ForegroundColor Green
}
Write-Host ""
Write-Host "Deployed functions (target: $stagingRef):" -ForegroundColor Cyan
foreach ($func in $functions) {
    Write-Host "  - $func" -ForegroundColor Gray
}
Write-Host ""
Write-Host "Deprecated functions enforced by CI deploy-check job." -ForegroundColor DarkGray
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Cyan
Write-Host "  1. Undeploy removed functions: supabase functions delete <name> --project-ref `$env:STAGING_PROJECT_REF"
Write-Host "  2. Verify secrets remain configured in Supabase dashboard"
Write-Host "  3. Update .env.staging with your project URL and anon key"
Write-Host "  4. Run: flutter run"
Write-Host "  5. Execute verify_rls.sql in SQL Editor"
Write-Host "  6. Complete docs/acceptance-checklist.md"
