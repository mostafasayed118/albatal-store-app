"""Fail-closed CI consistency checks (migrations + localization parity).

Run from the repository root:  python scripts/check_ci_consistency.py
No network, no secrets, no Supabase calls. Read-only.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS = ROOT / "supabase" / "migrations"
ARTIFACT = ROOT / "scripts" / "run_all_migrations.sql"
ARB = ROOT / "l10n"
MIGRATION_RE = re.compile(r"^(\d{3})_.*\.sql$")
MARKER_RE = re.compile(r"^-- MIGRATION: (.+)$", re.MULTILINE)

errors: list[str] = []


def check_migrations() -> None:
    files = sorted(
        (p for p in MIGRATIONS.glob("*.sql") if MIGRATION_RE.match(p.name)),
        key=lambda p: p.name,
    )
    if not files:
        errors.append("No numbered migrations found")
        return

    numbers = [int(MIGRATION_RE.match(p.name).group(1)) for p in files]
    duplicates = sorted({n for n in numbers if numbers.count(n) > 1})
    if duplicates:
        errors.append(f"Duplicate migration numbers: {duplicates}")
    if any(n <= 0 for n in numbers):
        errors.append("Migration numbers must be positive")
    # Historical gap at 023 is intentional (deleted stub); do not flag gaps.

    artifact = ARTIFACT.read_text(encoding="utf-8")
    markers = list(MARKER_RE.finditer(artifact))
    present = [m.group(1) for m in markers]
    if present != sorted(present):
        errors.append("run_all_migrations.sql markers are out of order")
    for path in files:
        if path.name not in present:
            errors.append(f"run_all_migrations.sql missing migration: {path.name}")

    # Freshness: each migration's non-empty lines must be present in its block.
    for index, match in enumerate(markers):
        end = markers[index + 1].start() if index + 1 < len(markers) else len(artifact)
        block = artifact[match.end():end]
        block_lines = {line.strip() for line in block.splitlines() if line.strip()}
        name = match.group(1)
        source = MIGRATIONS / name
        if not source.exists():
            errors.append(f"Artifact references unknown migration: {name}")
            continue
        missing = [
            line.strip()
            for line in source.read_text(encoding="utf-8").splitlines()
            if line.strip() and line.strip() not in block_lines
        ]
        if missing:
            preview = "; ".join(missing[:2])[:160]
            errors.append(f"run_all_migrations.sql stale for {name}: {preview}")

    print(f"Checked {len(files)} migrations against the combined artifact.")


def check_arb_parity() -> None:
    en_path = ARB / "app_en.arb"
    ar_path = ARB / "app_ar.arb"
    en = json.loads(en_path.read_text(encoding="utf-8"))
    ar = json.loads(ar_path.read_text(encoding="utf-8"))
    en_keys = {k for k in en if not k.startswith("@")}
    ar_keys = {k for k in ar if not k.startswith("@")}
    if len(en_keys) != len(ar_keys):
        errors.append(
            f"ARB key count differs: en={len(en_keys)} ar={len(ar_keys)}"
        )
    missing_in_ar = sorted(en_keys - ar_keys)
    missing_in_en = sorted(ar_keys - en_keys)
    if missing_in_ar:
        errors.append(f"ARB keys missing in ar: {missing_in_ar[:10]}")
    if missing_in_en:
        errors.append(f"ARB keys missing in en: {missing_in_en[:10]}")
    print(f"ARB parity: en={len(en_keys)} ar={len(ar_keys)}")


def main() -> None:
    check_migrations()
    check_arb_parity()
    if errors:
        for error in errors:
            print(f"::error::{error}", file=sys.stderr)
        raise SystemExit(1)
    print("CI consistency checks passed.")


if __name__ == "__main__":
    main()
