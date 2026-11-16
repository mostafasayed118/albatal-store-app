"""Read-only, redacting secret scan of the full git history.

Emits ONLY: commit hash, path, line, category, severity, and a first-4-chars
indicator. It never prints or stores a matched secret value.

Usage: python scripts/scan_history_secrets.py > <redacted-output.json>
"""

from __future__ import annotations

import base64
import json
import math
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path


def git(*args: str) -> str:
    result = subprocess.run(
        ["git", *args], capture_output=True, text=True, errors="replace"
    )
    if result.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {result.stderr[:200]}")
    return result.stdout


def indicator(value: str) -> str:
    """Never emit more than the first 4 characters of a candidate."""
    cleaned = value.strip()
    return (cleaned[:4] + "****") if cleaned else "[REDACTED]"


def shannon(value: str) -> float:
    if not value:
        return 0.0
    counts: dict[str, int] = defaultdict(int)
    for char in value:
        counts[char] += 1
    length = len(value)
    return -sum((n / length) * math.log2(n / length) for n in counts.values())


# (name, compiled regex, severity, category)
PATTERNS: list[tuple[str, re.Pattern[str], str, str]] = [
    ("supabase_access_token", re.compile(r"sbp_[A-Za-z0-9]{20,}"), "Critical", "Supabase sbp_ token"),
    ("jwt", re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"), "High", "JWT"),
    ("stripe_live_key", re.compile(r"sk_live_[A-Za-z0-9]{16,}"), "Critical", "Payment secret"),
    ("stripe_test_key", re.compile(r"sk_test_[A-Za-z0-9]{16,}"), "Medium", "Payment test secret"),
    ("google_api_key", re.compile(r"AIza[A-Za-z0-9_-]{35}"), "Medium", "Google API key"),
    ("sentry_token", re.compile(r"sntrys_[A-Za-z0-9]{20,}"), "High", "Sentry auth token"),
    ("oauth_client_secret", re.compile(r"GOCSPX-[A-Za-z0-9_-]{20,}"), "High", "OAuth client secret"),
    ("pem_private_key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----"), "Critical", "Private key"),
    ("pkcs12_marker", re.compile(r"BEGIN PKCS12|MII[A-Za-z0-9+/]{60,}={0,2}"), "High", "PKCS12/base64 keystore"),
    ("sentry_dsn", re.compile(r"https://[A-Za-z0-9]+@[A-Za-z0-9.-]*ingest\.sentry\.io/\d+"), "Low", "Sentry DSN"),
    ("assigned_secret", re.compile(
        r"(?i)\b(?:password|passwd|secret|token|api[_-]?key|apikey|private[_-]?key|access[_-]?key)\b\s*[:=]\s*['\"]?([A-Za-z0-9_\-+/=]{16,})"
    ), "Medium", "High-entropy assigned secret"),
]

SENSITIVE_PATHS = re.compile(
    r"(?:^|/)(?:\.env(?:\.[A-Za-z0-9_-]+)?|key\.properties|.*\.jks|.*\.keystore|.*\.p12|.*\.pem|google-services\.json|GoogleService-Info\.plist)$",
    re.IGNORECASE,
)
SQL_INSERT = re.compile(r"\bINSERT\s+INTO\b", re.IGNORECASE)
PII_EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
PII_PHONE = re.compile(r"(?:\+?20)?1[0-9]{9}\b")


def decode_jwt_role(token: str) -> str:
    try:
        payload = token.split(".")[1]
        payload += "=" * (-len(payload) % 4)
        data = json.loads(base64.urlsafe_b64decode(payload).decode("utf-8", "replace"))
        role = data.get("role")
        return str(role) if isinstance(role, str) else "none"
    except Exception:
        return "undecodable"


def main() -> None:
    refs = git("for-each-ref", "--format=%(refname)").splitlines()
    commits = git("rev-list", "--all", "--reflog").splitlines()
    unique_commits = sorted(set(commits))
    objects = git("rev-list", "--objects", "--all", "--reflog").splitlines()

    oid_paths: dict[str, set[str]] = defaultdict(set)
    for line in objects:
        parts = line.split(" ", 1)
        if len(parts) == 2 and parts[0]:
            oid_paths[parts[0]].add(parts[1])

    oids = list(oid_paths)
    check_input = "\n".join(oids) + "\n"
    checked = subprocess.run(
        ["git", "cat-file", "--batch-check"],
        input=check_input, capture_output=True, text=True, errors="replace", check=True,
    ).stdout.splitlines()
    blobs = [
        line.split()[0]
        for line in checked
        if len(line.split()) >= 2 and line.split()[1] == "blob"
    ]

    head_files = set(
        p for p in git("ls-tree", "-r", "--name-only", "HEAD").splitlines() if p
    )

    # blob oid -> list of redacted findings
    blob_findings: dict[str, list[dict[str, object]]] = defaultdict(list)
    for oid in blobs:
        content = subprocess.run(
            ["git", "cat-file", "blob", oid], capture_output=True, check=True
        ).stdout
        if b"\x00" in content:
            continue
        text = content.decode("utf-8", "replace")
        paths = sorted(oid_paths[oid])
        path = paths[0] if paths else "<unknown>"

        if SENSITIVE_PATHS.search(path):
            blob_findings[oid].append({
                "path": path, "line": 0, "rule": "sensitive_path",
                "severity": "High", "category": "Sensitive filename",
                "indicator": "[PATH ONLY]", "role": None,
            })

        for lineno, line in enumerate(text.splitlines(), 1):
            for name, pattern, severity, category in PATTERNS:
                for match in pattern.finditer(line):
                    value = match.group(1) if match.groups() else match.group(0)
                    if name == "assigned_secret" and shannon(value) < 4.0:
                        continue
                    role = None
                    effective_severity = severity
                    if name == "jwt":
                        role = decode_jwt_role(match.group(0))
                        if role == "anon":
                            effective_severity = "Info"
                        elif role == "service_role":
                            effective_severity = "Critical"
                    blob_findings[oid].append({
                        "path": path, "line": lineno, "rule": name,
                        "severity": effective_severity, "category": category,
                        "indicator": indicator(value), "role": role,
                    })

        if path.lower().endswith(".sql") and SQL_INSERT.search(text):
            emails = len(PII_EMAIL.findall(text))
            phones = len(PII_PHONE.findall(text))
            blob_findings[oid].append({
                "path": path, "line": 0, "rule": "sql_dump_pii",
                "severity": "Medium" if (emails or phones) else "Low",
                "category": "SQL dump with INSERT",
                "indicator": f"emails={emails} phones={phones}", "role": None,
            })

    # Map blobs with findings to the commits that introduced/contain them.
    findings: list[dict[str, object]] = []
    for oid, hits in blob_findings.items():
        commits_for_blob = git("log", "--all", "--reflog", "--format=%H", f"--find-object={oid}").splitlines()
        commit_list = sorted(set(c for c in commits_for_blob if c))
        if not commit_list:
            commit_list = ["<unattributed>"]
        for hit in hits:
            for commit in commit_list:
                findings.append({
                    "commit": commit,
                    "path": hit["path"],
                    "line": hit["line"],
                    "rule": hit["rule"],
                    "severity": hit["severity"],
                    "category": hit["category"],
                    "indicator": hit["indicator"],
                    "role": hit["role"],
                    "in_head": hit["path"] in head_files,
                })

    # Deduplicate by (commit, path, line, rule, indicator).
    seen: set[tuple[object, ...]] = set()
    deduped = []
    for finding in findings:
        key = (
            finding["commit"], finding["path"], finding["line"],
            finding["rule"], finding["indicator"],
        )
        if key not in seen:
            seen.add(key)
            deduped.append(finding)

    authors = git("log", "--all", "--format=%an|%ae").splitlines()
    author_pairs = sorted(set(a for a in authors if a))
    personal_like = sum(
        1 for pair in author_pairs
        if re.search(r"@(gmail|yahoo|hotmail|outlook|icloud|proton|mail)\.", pair, re.I)
    )

    report = {
        "refs_scanned": len(refs),
        "commits_scanned": len(unique_commits),
        "blobs_scanned": len(blobs),
        "findings": deduped,
        "author_identity_count": len(author_pairs),
        "author_personal_like_count": personal_like,
        "note": "Values are redacted to first-4-chars; no secret is emitted.",
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
