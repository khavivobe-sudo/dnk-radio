"""Repair mojibake in the shipped docs and stamp the real version.

## Problem 1: mojibake in the markdown files

`ARCHITECTURE.md` and `backend/package.json` contained a broken em dash: the three
UTF-8 bytes of U+2014 (`E2 80 94`) decoded as Latin-1 and re-encoded as UTF-8. The
cause is a tool reading the file as cp1252 and writing it back. The signatures that
identify it are built from escapes below so this file does not itself trip a scan.

The fix is mechanical: encode as latin-1, decode as utf-8. When a file is only
*singly* mangled this round-trips cleanly; files that are already correct are left
alone because the round-trip fails on them (which is the detection).

## Problem 2: the version stamp goes stale

The handover version lives in three places — `app/pubspec.yaml`,
`backend/package.json` and `AppConfig.version` in `app/lib/core/config/app_config.dart`.
This script pins all three to [TARGET_APP_VERSION] / [TARGET_BACKEND_VERSION], so a
release bump that forgets one of them is caught by running the script, and a build
can never be stamped with last release's number.

Run: python tools/repair_and_stamp.py --check   # report only
     python tools/repair_and_stamp.py           # repair + stamp
"""
from __future__ import annotations

import argparse
import io
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The single source of truth for this release stamp.
TARGET_APP_VERSION = "5.0.0"
TARGET_BUILD_NUMBER = "50"
TARGET_BACKEND_VERSION = "5.0.0"
APP_VERSION_LINE = f"version: {TARGET_APP_VERSION}+{TARGET_BUILD_NUMBER}"

# Files worth checking for double-encoding. Docs and configs only: source files are
# compiled, so a byte-level fix there would need a re-verify pass.
CANDIDATES = [
    "ARCHITECTURE.md",
    "CONTRIBUTING.md",
    "KE-HOACH-v5.0.md",
    "README-BAN-GIAO.md",
    "backend/package.json",
    "app/pubspec.yaml",
]

# Mojibake signatures worth detecting before attempting a repair. Written with
# \u escapes so this file contains no mojibake of its own — a scan of the tree
# should find these byte patterns only in damaged data, never in the repair tool.
MARKERS = [
    "\u00c3\u00a2\u00e2\u20ac",  # double-encoded prefix
    "\u00c3\u0192",                # uppercase A-tilde, then F-hook
    "\u00c3\u201a",                # uppercase A-tilde, then single low quote
    "\u00e2\u20ac",                # the surviving half of a split em dash
]


def repair(path: str) -> tuple[bool, int]:
    """Attempt the latin-1 → utf-8 round trip. Returns (changed, markers_after)."""
    raw = open(path, "rb").read()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return False, 0

    before = sum(text.count(m) for m in MARKERS)
    if before == 0:
        return False, 0

    # Strip a BOM if present: it cannot be encoded as latin-1 and is not wanted.
    bom = text.startswith("\ufeff")
    body = text.lstrip("\ufeff")

    try:
        fixed = body.encode("latin-1").decode("utf-8")
    except (UnicodeEncodeError, UnicodeDecodeError):
        return False, before

    after = sum(fixed.count(m) for m in MARKERS)
    if after >= before:
        return False, before

    io.open(path, "w", encoding="utf-8", newline="").write(fixed)
    print(f"  repaired {os.path.relpath(path, ROOT)}: {before} markers -> {after}" + (" (BOM stripped)" if bom else ""))
    return True, after


def stamp_versions(check_only: bool = False) -> int:
    """Pin the version in all three places. Returns the number of stale spots."""
    stale = 0

    # ---- app/pubspec.yaml -------------------------------------------
    p = os.path.join(ROOT, "app", "pubspec.yaml")
    s = io.open(p, encoding="utf-8").read()
    m = re.search(r"^version:\s*(\S+)", s, re.M)
    if m:
        old = m.group(1)
        if old != f"{TARGET_APP_VERSION}+{TARGET_BUILD_NUMBER}":
            stale += 1
            if check_only:
                print(f"  STALE pubspec version: {old} (want {APP_VERSION_LINE[9:]})")
            else:
                s = re.sub(
                    r"^version:\s*\S+", APP_VERSION_LINE, s, count=1, flags=re.M
                )
                io.open(p, "w", encoding="utf-8", newline="").write(s)
                print(f"  pubspec version: {old} -> {APP_VERSION_LINE[9:]}")
        else:
            print(f"  pubspec version ok ({old})")

    # ---- app/lib/core/config/app_config.dart ------------------------
    p = os.path.join(ROOT, "app", "lib", "core", "config", "app_config.dart")
    if os.path.exists(p):
        s = io.open(p, encoding="utf-8").read()
        new = re.sub(
            r"static const String version = '[^']*';",
            f"static const String version = '{TARGET_APP_VERSION}';",
            s,
        )
        new = re.sub(
            r"static const String buildNumber = '[^']*';",
            f"static const String buildNumber = '{TARGET_BUILD_NUMBER}';",
            new,
        )
        if new != s:
            stale += 1
            if check_only:
                print(
                    f"  STALE app_config version (want {TARGET_APP_VERSION}"
                    f"+{TARGET_BUILD_NUMBER})"
                )
            else:
                io.open(p, "w", encoding="utf-8", newline="").write(new)
                print(
                    f"  app_config version -> {TARGET_APP_VERSION}"
                    f"+{TARGET_BUILD_NUMBER}"
                )
        else:
            print(f"  app_config version ok ({TARGET_APP_VERSION}+{TARGET_BUILD_NUMBER})")

    # ---- backend/package.json ---------------------------------------
    p = os.path.join(ROOT, "backend", "package.json")
    data = json.load(io.open(p, encoding="utf-8"))
    if data.get("version") != TARGET_BACKEND_VERSION:
        stale += 1
        old = data.get("version")
        if check_only:
            print(f"  STALE backend version: {old} (want {TARGET_BACKEND_VERSION})")
        else:
            data["version"] = TARGET_BACKEND_VERSION
            io.open(p, "w", encoding="utf-8", newline="").write(
                json.dumps(data, indent=2, ensure_ascii=False) + "\n"
            )
            print(f"  backend version: {old} -> {TARGET_BACKEND_VERSION}")
    else:
        print(f"  backend version ok ({TARGET_BACKEND_VERSION})")

    return stale


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check",
        action="store_true",
        help="report stale versions and mojibake without writing anything",
    )
    args = parser.parse_args()

    sys.stdout.reconfigure(encoding="utf-8")
    print("Repairing mojibake")
    print("=" * 62)
    any_change = False
    for rel in CANDIDATES:
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            continue
        if args.check:
            raw = open(path, "rb").read()
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                print(f"  {rel}: not valid UTF-8")
                continue
            found = sum(text.count(m) for m in MARKERS)
            if found:
                print(f"  {rel}: {found} mojibake markers")
                any_change = True
        else:
            changed, _ = repair(path)
            any_change = any_change or changed
    if not any_change:
        print("  no mojibake found in the checked files")

    print("\nStamping versions")
    print("=" * 62)
    stale = stamp_versions(check_only=args.check)

    if args.check and stale:
        print(f"\n{stale} version stamp(s) stale.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
