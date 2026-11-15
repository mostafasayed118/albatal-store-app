@echo off
REM Al Batal Elite - Staging Deployment Script (Windows wrapper)
REM
REM This wrapper exists for backwards compatibility. All safety checks live in
REM deploy-staging.ps1: dry-run by default, STAGING_PROJECT_REF required,
REM production ref refused, no `supabase link`, no --linked.
REM
REM Usage: scripts\deploy-staging.bat [--confirm] [--dry-run]

setlocal
REM Capture the script directory before shift: shift mutates %0, so %~dp0
REM would otherwise resolve to the current directory.
set "SCRIPT_DIR=%~dp0"
set "PS_ARGS="

:parse
if "%~1"=="" goto run
if /I "%~1"=="--confirm" (
    set "PS_ARGS=%PS_ARGS% -Confirm"
) else if /I "%~1"=="--dry-run" (
    set "PS_ARGS=%PS_ARGS% -DryRun"
) else if /I "%~1"=="--help" (
    goto help
) else if /I "%~1"=="-h" (
    goto help
) else (
    echo ERROR: unknown argument: %~1
    echo Usage: scripts\deploy-staging.bat [--confirm] [--dry-run]
    exit /b 1
)
shift
goto parse

:run
rem Run from the repository root so .env.staging and repo-relative paths resolve
rem the same way regardless of the caller's current directory.
pushd "%SCRIPT_DIR%.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%deploy-staging.ps1" %PS_ARGS%
set "RC=%errorlevel%"
popd
exit /b %RC%

:help
echo Usage: scripts\deploy-staging.bat [--confirm] [--dry-run]
echo.
echo   --dry-run   Print every command without executing it (default).
echo   --confirm   Apply migrations and deploy Edge Functions to staging.
echo.
echo Required environment:
echo   STAGING_PROJECT_REF   Staging Supabase project ref.
echo.
echo See docs/ENVIRONMENTS.md.
exit /b 0
