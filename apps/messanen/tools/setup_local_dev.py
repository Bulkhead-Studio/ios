#!/usr/bin/env python3
"""Create gitignored Config/LocalSigning.xcconfig (0600) by reusing local signing + Gemini key.

Reads DEVELOPMENT_TEAM / bundle prefix from ~/Code/quack/ios/QuackCompanion/Config/LocalSigning.xcconfig
and GEMINI_API_KEY from ~/.config/quack/secrets.env without printing any secret values.
"""

from __future__ import annotations

import os
import re
from pathlib import Path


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


def main() -> int:
    repo = Path(__file__).resolve().parent.parent
    quack_signing = Path.home() / "Code/quack/ios/QuackCompanion/Config/LocalSigning.xcconfig"
    quack_secrets = Path.home() / ".config/quack/secrets.env"

    signing = parse_kv(quack_signing)
    secrets = parse_kv(quack_secrets)

    team = signing.get("DEVELOPMENT_TEAM", "")
    quack_prefix = signing.get("QUACK_BUNDLE_ID_PREFIX", "")
    if quack_prefix:
        # Derive reverse-DNS bundle ID cleanly (keep 2-part orgs intact; swap trailing app segment for 3+ parts).
        parts = quack_prefix.split(".")
        prefix = ".".join(parts[:-1] + ["messanen"]) if len(parts) >= 3 else f"{quack_prefix}.messanen"
    else:
        prefix = "com.example.messanen"

    gemini_key = os.environ.get("GEMINI_API_KEY", "").strip() or secrets.get("GEMINI_API_KEY", "")

    dest = repo / "Config/LocalSigning.xcconfig"
    lines = [
        "// Auto-generated gitignored local signing & DEBUG-only dev config (mode 0600).",
        "// Never commit this file.",
        "",
        f"DEVELOPMENT_TEAM = {team}" if team else "// DEVELOPMENT_TEAM = YOUR_TEAM_ID",
        f"MESSANEN_BUNDLE_ID_PREFIX = {prefix}",
        "MESSANEN_APP_GROUP = group.$(MESSANEN_BUNDLE_ID_PREFIX)",
        "CODE_SIGN_STYLE = Automatic",
    ]
    if gemini_key:
        # Debug-only xcconfig conditional so Release archives NEVER embed the dev key.
        lines.append(f"MESSANEN_DEV_GEMINI_API_KEY[config=Debug] = {gemini_key}")

    dest.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(dest, 0o600)

    print(
        f"Wrote {dest.name} (mode 0600): "
        f"team={'configured' if bool(re.fullmatch(r'[A-Z0-9]{10}', team)) else 'missing'}, "
        f"bundle_prefix_derived={bool(quack_prefix)}, "
        f"debug_gemini_key={'configured' if bool(gemini_key) else 'missing'}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
