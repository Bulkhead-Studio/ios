#!/usr/bin/env python3
"""Executable repository invariants & negative-control self-tests for bulkhead-ios.

Owns: deterministic structural checks replacing prose guardrails in AGENTS.md.
Excludes: heavy builds or integration suites (invoked separately via repo test commands).

Pipeline:
  discover tracked files -> run scoped checks -> JSON or human scorecard (0=ok, 1=fail, 2=usage)
"""

from __future__ import annotations

import argparse
import ast
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Callable


def run_cmd(argv: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        argv,
        cwd=str(cwd) if cwd else None,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def git_tracked_files(root: Path) -> list[str]:
    res = run_cmd(["git", "-C", str(root), "ls-files", "-coz", "--exclude-standard"])
    if res.returncode == 0:
        return sorted(p for p in res.stdout.split("\0") if p)
    return sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file() and ".git" not in p.parts)


def check_script_syntax(root: Path) -> tuple[str, str]:
    errors: list[str] = []
    counts = {"sh": 0, "py": 0, "json": 0}
    for rel in git_tracked_files(root):
        p = root / rel
        if not p.is_file() or p.is_symlink() or "third_party" in Path(rel).parts:
            continue
        if rel.endswith(".sh"):
            counts["sh"] += 1
            r = run_cmd(["bash", "-n", str(p)])
            if r.returncode != 0:
                errors.append(f"{rel}: {(r.stderr or r.stdout).strip()}")
        elif rel.endswith(".py"):
            counts["py"] += 1
            try:
                ast.parse(p.read_text(encoding="utf-8", errors="replace"), filename=rel)
            except SyntaxError as exc:
                errors.append(f"{rel}:{exc.lineno}: {exc.msg}")
        elif rel.endswith(".json"):
            counts["json"] += 1
            try:
                json.loads(p.read_text(encoding="utf-8", errors="replace"))
            except json.JSONDecodeError as exc:
                errors.append(f"{rel}: {exc}")
    if errors:
        return "fail", "; ".join(errors[:5])
    return "pass", f"syntax ok ({counts['sh']} .sh, {counts['py']} .py, {counts['json']} .json)"


def check_docs(root: Path) -> tuple[str, str]:
    gate = root / "scripts" / "check-docs.sh"
    if not gate.is_file():
        return "fail", "missing scripts/check-docs.sh -> run `aos gates sync`"
    r = run_cmd(["bash", str(gate), "--root", str(root)])
    if r.returncode != 0:
        return "fail", (r.stderr or r.stdout).strip()
    return "pass", r.stdout.strip()


def check_private(root: Path) -> tuple[str, str]:
    gate = root / "scripts" / "check-private.sh"
    if not gate.is_file():
        return "fail", "missing scripts/check-private.sh -> run `aos gates sync`"
    r = run_cmd(["bash", str(gate), "--root", str(root)])
    if r.returncode != 0:
        return "fail", (r.stdout + "\n" + r.stderr).strip()
    return "pass", r.stdout.strip()


def check_makefile_fail_closed(root: Path) -> tuple[str, str]:
    mk = root / "Makefile"
    if not mk.is_file():
        return "pass", "no Makefile"
    hits = [
        idx
        for idx, line in enumerate(mk.read_text(encoding="utf-8", errors="replace").splitlines(), 1)
        if re.search(r"Skipping\b", line, re.IGNORECASE) and not re.search(r"\bexit\s+[1-9]", line)
    ]
    if hits:
        return "fail", f"silent skip in Makefile line(s) {hits} -> fail closed with non-zero exit"
    return "pass", "Makefile fail-closed"


def check_xcconfig_override_order(root: Path) -> tuple[str, str]:
    assign_re = re.compile(r"^\s*(?:[A-Z0-9_]*BUNDLE_ID_PREFIX|DEVELOPMENT_TEAM)\s*=")
    include_re = re.compile(r'^\s*#include\??\s+"[^"]*LocalSigning\.xcconfig"')
    violations: list[str] = []
    checked = 0
    for rel in git_tracked_files(root):
        if not rel.endswith(".xcconfig") or rel.endswith(".example"):
            continue
        p = root / rel
        if not p.is_file() or p.is_symlink():
            continue
        checked += 1
        last_assign = 0
        last_include = 0
        for idx, raw in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            line = raw.split("//", 1)[0]
            if assign_re.match(line):
                last_assign = idx
            elif include_re.match(line):
                last_include = idx
        if last_assign and last_include and last_include < last_assign:
            violations.append(
                f"{rel}: LocalSigning.xcconfig included at line {last_include} before default assignment at line {last_assign}"
            )
    if violations:
        return (
            "fail",
            "; ".join(violations[:5])
            + " -> move #include? LocalSigning.xcconfig after default prefix/team assignments so local overrides win",
        )
    return "pass", f"xcconfig override order ok ({checked} .xcconfig files)"


def check_offline_vessels_zero_network(root: Path) -> tuple[str, str]:
    offline_apps = ("tare", "gram")
    forbidden = re.compile(r"\b(URLSession|AuthenticationServices|import\s+Network)\b")
    hits: list[str] = []
    swift_count = 0
    for app in offline_apps:
        app_dir = root / "apps" / app
        if not app_dir.is_dir():
            continue
        prefix = f"apps/{app}/"
        for rel in git_tracked_files(root):
            if not rel.startswith(prefix) or not rel.endswith(".swift"):
                continue
            p = root / rel
            if not p.is_file() or p.is_symlink():
                continue
            swift_count += 1
            for idx, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                stripped = line.lstrip()
                if stripped.startswith("//") or stripped.startswith("*"):
                    continue
                m = forbidden.search(line)
                if m:
                    hits.append(f"{rel}:{idx} ({m.group(1)})")
    if hits:
        return (
            "fail",
            f"Offline Bulkhead vessels (Tare, Gram) must stay 100% zero-network; found {', '.join(hits[:5])} -> "
            "remove network/OAuth calls and keep reads/writes local to Apple Health / iCloud container",
        )
    return "pass", f"apps/tare & apps/gram zero-network ok ({swift_count} .swift files)"


def check_messanen_zero_network(root: Path) -> tuple[str, str]:
    messanen_dir = root / "apps" / "messanen"
    if not messanen_dir.is_dir():
        return "pass", "no apps/messanen"
    forbidden = re.compile(r"\b(URLSession|AuthenticationServices|import\s+Network)\b")
    hits: list[str] = []
    swift_count = 0
    for rel in git_tracked_files(root):
        if not rel.startswith("apps/messanen/") or not rel.endswith(".swift"):
            continue
        p = root / rel
        if not p.is_file() or p.is_symlink():
            continue
        swift_count += 1
        for idx, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            stripped = line.lstrip()
            if stripped.startswith("//") or stripped.startswith("*"):
                continue
            m = forbidden.search(line)
            if m:
                hits.append(f"{rel}:{idx} ({m.group(1)})")
    if hits:
        return "fail", f"Messanen must stay 100% zero-network; found {', '.join(hits[:5])} -> remove network/OAuth code and use on-device MessanenAI/MessanenCore"
    return "pass", f"apps/messanen zero-network ok ({swift_count} .swift files)"


def check_messanen_no_classification_ui(root: Path) -> tuple[str, str]:
    messanen_dir = root / "apps" / "messanen"
    if not messanen_dir.is_dir():
        return "pass", "no apps/messanen"
    forbidden = re.compile(r"com\.apple\.identitylookup\.classification-ui|\bILClassificationUIExtensionViewController\b")
    hits: list[str] = []
    scanned = 0
    for rel in git_tracked_files(root):
        if not rel.startswith("apps/messanen/") or not (rel.endswith(".plist") or rel.endswith(".swift")):
            continue
        p = root / rel
        if not p.is_file() or p.is_symlink():
            continue
        scanned += 1
        for idx, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if rel.endswith(".swift") and line.lstrip().startswith(("//", "*")):
                continue
            m = forbidden.search(line)
            if m:
                hits.append(f"{rel}:{idx} ({m.group(0)})")
    if hits:
        return (
            "fail",
            f"zero-network Messanen cannot embed ILClassificationUIExtension (found {', '.join(hits[:5])}): "
            "iOS classification-ui Seatbelt blocks App Group files (513), Keychain (-25291), UserDefaults (cfprefsd), "
            "UIPasteboard, and openURL, and disables Messages swipe-left 'Delete and Report Spam' -> "
            "use Control Center / in-app Paste & Block Sender instead",
        )
    return "pass", f"apps/messanen has no zero-server classification-ui extension ({scanned} files)"


def selftest_controls(root: Path) -> tuple[str, str]:
    errors: list[str] = []
    # 1. Verify bundled check-docs & check-private negative controls
    for name in ("check-docs.sh", "check-private.sh"):
        gate = root / "scripts" / name
        if gate.is_file():
            r = run_cmd(["bash", str(gate), "--self-test"])
            if r.returncode != 0:
                errors.append(f"{name} --self-test failed: {(r.stderr or r.stdout).strip()}")
    # 2. Verify syntax, Makefile & Messanen invariants catch synthetic defects
    with tempfile.TemporaryDirectory() as td:
        p = Path(td)
        (p / "bad.py").write_text("def broken(:\n    pass\n", encoding="utf-8")
        st, _ = check_script_syntax(p)
        if st != "fail":
            errors.append("check_script_syntax missed broken .py")
        (p / "Makefile").write_text("lint:\n\t@echo Skipping.\n", encoding="utf-8")
        st_mk, _ = check_makefile_fail_closed(p)
        if st_mk != "fail":
            errors.append("check_makefile_fail_closed missed silent Skipping")
        bad_tare_swift = p / "apps" / "tare" / "Sources" / "BadNet.swift"
        bad_tare_swift.parent.mkdir(parents=True, exist_ok=True)
        bad_tare_swift.write_text("import Network\nlet s = URLSession.shared\n", encoding="utf-8")
        st_tare_net, _ = check_offline_vessels_zero_network(p)
        if st_tare_net != "fail":
            errors.append("check_offline_vessels_zero_network missed apps/tare URLSession/Network")
        bad_swift = p / "apps" / "messanen" / "App" / "BadNet.swift"
        bad_swift.parent.mkdir(parents=True, exist_ok=True)
        bad_swift.write_text("import Foundation\nlet s = URLSession.shared\n", encoding="utf-8")
        st_net, _ = check_messanen_zero_network(p)
        if st_net != "fail":
            errors.append("check_messanen_zero_network missed URLSession.shared")
        bad_plist = p / "apps" / "messanen" / "ReporterExtension" / "Info.plist"
        bad_plist.parent.mkdir(parents=True, exist_ok=True)
        bad_plist.write_text("<plist><dict><string>com.apple.identitylookup.classification-ui</string></dict></plist>\n", encoding="utf-8")
        st_cls, _ = check_messanen_no_classification_ui(p)
        if st_cls != "fail":
            errors.append("check_messanen_no_classification_ui missed classification-ui plist")
        bad_xc = p / "Config" / "Base.xcconfig"
        bad_xc.parent.mkdir(parents=True, exist_ok=True)
        bad_xc.write_text(
            '#include? "LocalSigning.xcconfig"\nBULKHEAD_BUNDLE_ID_PREFIX = studio.bulkhead.dev\n',
            encoding="utf-8",
        )
        st_xc_bad, _ = check_xcconfig_override_order(p)
        if st_xc_bad != "fail":
            errors.append("check_xcconfig_override_order missed include-before-default")
        bad_xc.write_text(
            'BULKHEAD_BUNDLE_ID_PREFIX = studio.bulkhead.dev\n#include? "LocalSigning.xcconfig"\n',
            encoding="utf-8",
        )
        st_xc_ok, _ = check_xcconfig_override_order(p)
        if st_xc_ok != "pass":
            errors.append("check_xcconfig_override_order false-failed valid include-last xcconfig")
    if errors:
        return "fail", "; ".join(errors)
    return "pass", "self-tests ok (docs, private, syntax, makefile, xcconfig-override-order, offline-vessels-zero-network, messanen-zero-network, messanen-no-classification-ui negative controls)"


def main() -> int:
    ap = argparse.ArgumentParser(description="Verify bulkhead-ios executable invariants.")
    ap.add_argument("--root", default="", help="Repository root")
    ap.add_argument("--json", action="store_true", help="Emit JSON scorecard")
    ap.add_argument("--self-test", action="store_true", help="Run negative-control self-tests")
    ap.add_argument("--scope", action="append", default=[], help="Comma-separated/repeatable check IDs")
    args = ap.parse_args()

    root = Path(args.root).resolve() if args.root else Path(__file__).resolve().parent.parent
    suite: list[tuple[str, Callable[[Path], tuple[str, str]]]] = [
        ("script-syntax", check_script_syntax),
        ("check-docs", check_docs),
        ("check-private", check_private),
        ("makefile-fail-closed", check_makefile_fail_closed),
        ("xcconfig-override-order", check_xcconfig_override_order),
        ("offline-vessels-zero-network", check_offline_vessels_zero_network),
        ("messanen-zero-network", check_messanen_zero_network),
        ("messanen-no-classification-ui", check_messanen_no_classification_ui),
    ]
    if args.self_test:
        suite.append(("self-test:controls", selftest_controls))

    if args.scope:
        requested = [tok.strip() for raw in args.scope for tok in raw.split(",") if tok.strip()]
        if not requested:
            ap.error("--scope requires at least one non-empty check ID")
        available = {cid for cid, _ in suite}
        unknown = sorted(set(requested) - available)
        if unknown:
            ap.error(f"unknown --scope check ID(s): {', '.join(unknown)}")
        wanted = set(requested)
        suite = [item for item in suite if item[0] in wanted]

    results: list[dict[str, Any]] = []
    failed = False
    for cid, fn in suite:
        t0 = time.monotonic()
        status, detail = fn(root)
        if status == "fail":
            failed = True
        results.append({"id": cid, "status": status, "duration_ms": int((time.monotonic() - t0) * 1000), "detail": detail})

    if args.json:
        print(json.dumps({"ok": not failed, "root": str(root), "checks": results}, indent=2))
    else:
        for r in results:
            print(f"[{r['status'].upper()}] {r['id']} ({r['duration_ms']}ms): {r['detail']}")
        if failed:
            print("check-invariants: FAILED", file=sys.stderr)
        else:
            print(f"check-invariants: OK ({len(results)} checks)")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
