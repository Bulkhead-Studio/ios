#!/usr/bin/env python3
"""Configure the monorepo root Config/LocalSigning.xcconfig (mode 0600, gitignored) for Messanen.

Owns: idempotent setup/update of <repo-root>/Config/LocalSigning.xcconfig so developers maintain
a single gitignored signing file across all Bulkhead Studio apps, with optional Debug-only
MESSANEN_DEV_GEMINI_API_KEY injection. Never prints secret values or personal identifiers.
"""

from __future__ import annotations

import argparse
import os
import re
from pathlib import Path

TEAM_ID_RE = re.compile(r"^[A-Z0-9]{10}$")
DEFAULT_PREFIX = "studio.bulkhead.dev"
DEFAULT_MESSANEN_PREFIX = "$(BULKHEAD_BUNDLE_ID_PREFIX).messanen"
MANAGED_KEYS = {
    "DEVELOPMENT_TEAM",
    "BULKHEAD_BUNDLE_ID_PREFIX",
    "MESSANEN_BUNDLE_ID_PREFIX",
    "MESSANEN_DEV_GEMINI_API_KEY[config=Debug]",
}


def parse_kv(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    for raw in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith("//") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        if k.startswith("export "):
            k = k[7:].strip()
        v = v.strip().strip('"').strip("'").strip()
        if k and v:
            out[k] = v
    return out


def preserved_extra_lines(path: Path) -> list[str]:
    if not path.is_file():
        return []
    extras: list[str] = []
    for raw in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("//") or "=" not in line:
            continue
        k = line.split("=", 1)[0].strip()
        if k not in MANAGED_KEYS:
            extras.append(raw)
    return extras


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Configure monorepo root Config/LocalSigning.xcconfig (0600) for Messanen."
    )
    ap.add_argument("--team-id", default="", help="10-char Apple Developer Team ID (or env APPLE_TEAM_ID / DEVELOPMENT_TEAM)")
    ap.add_argument("--bundle-prefix", default="", help="Bulkhead bundle ID prefix (or env BULKHEAD_BUNDLE_ID_PREFIX)")
    ap.add_argument("--messanen-prefix", default="", help="Optional Messanen bundle ID override")
    ap.add_argument("--secrets-file", default="", help="Optional .env file containing GEMINI_API_KEY")
    ap.add_argument("--dry-run", action="store_true", help="Report resolved status without writing Config/LocalSigning.xcconfig")
    args = ap.parse_args()

    app_dir = Path(__file__).resolve().parent.parent
    repo_root = app_dir.parent.parent
    dest = repo_root / "Config" / "LocalSigning.xcconfig"

    existing = parse_kv(dest)
    secrets = parse_kv(Path(args.secrets_file).expanduser()) if args.secrets_file else {}

    team = (
        args.team_id.strip()
        or os.environ.get("APPLE_TEAM_ID", "").strip()
        or os.environ.get("DEVELOPMENT_TEAM", "").strip()
        or existing.get("DEVELOPMENT_TEAM", "")
    )
    if team == "YOUR_APPLE_TEAM_ID":
        team = ""

    bundle_prefix = (
        args.bundle_prefix.strip()
        or os.environ.get("BULKHEAD_BUNDLE_ID_PREFIX", "").strip()
        or existing.get("BULKHEAD_BUNDLE_ID_PREFIX", "")
        or DEFAULT_PREFIX
    )
    messanen_prefix = (
        args.messanen_prefix.strip()
        or existing.get("MESSANEN_BUNDLE_ID_PREFIX", "")
        or DEFAULT_MESSANEN_PREFIX
    )
    gemini_key = (
        os.environ.get("GEMINI_API_KEY", "").strip()
        or secrets.get("GEMINI_API_KEY", "")
        or existing.get("MESSANEN_DEV_GEMINI_API_KEY[config=Debug]", "")
    )

    lines = [
        "// Gitignored monorepo local signing & DEBUG-only dev config (mode 0600).",
        "// Shared across all Bulkhead Studio apps — NEVER commit this file.",
        "",
        f"DEVELOPMENT_TEAM = {team}" if team else "// DEVELOPMENT_TEAM = YOUR_APPLE_TEAM_ID",
        f"BULKHEAD_BUNDLE_ID_PREFIX = {bundle_prefix}",
        f"MESSANEN_BUNDLE_ID_PREFIX = {messanen_prefix}",
    ]
    if gemini_key:
        # Debug-only xcconfig conditional so Release archives NEVER embed the dev key.
        lines.append(f"MESSANEN_DEV_GEMINI_API_KEY[config=Debug] = {gemini_key}")

    extras = preserved_extra_lines(dest)
    if extras:
        lines.append("")
        lines.extend(extras)

    if not args.dry_run:
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text("\n".join(lines) + "\n", encoding="utf-8")
        os.chmod(dest, 0o600)

    legacy_local = app_dir / "Config" / "LocalSigning.xcconfig"
    if legacy_local.exists():
        print(f"WARNING: remove stale {legacy_local.relative_to(repo_root)}; monorepo root Config/LocalSigning.xcconfig is now authoritative.")

    action = "Dry-run" if args.dry_run else "Wrote"
    print(
        f"{action} {dest.relative_to(repo_root)} (mode 0600): "
        f"team={'configured' if bool(TEAM_ID_RE.fullmatch(team)) else 'missing'}, "
        f"bundle_prefix={'custom' if bundle_prefix != DEFAULT_PREFIX else 'default'}, "
        f"debug_gemini_key={'configured' if bool(gemini_key) else 'missing'}"
    )
    print("Deploy via Drydock: ./infra/drydock/deploy-wifi.sh apps/messanen Messanen <BULKHEAD_BUNDLE_ID_PREFIX>.messanen")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
