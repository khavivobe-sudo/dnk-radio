"""Verify the DNK Radio v6.0.0 source archive before handover.

Checks:
  1. Zip integrity (`testzip()`).
  2. All essential v6.0 monorepo files present (`apps/mobile`, `apps/edge-backend`,
     `apps/admin-portal`, `backend`, `.agents`, `tools`, `GEMINI.md`).
  3. Zero secret files (`.env`, `.keystore`, `local.properties`, `key.properties`).
  4. Zero credential/key patterns in text files AND zero staff admin identifiers
     inside `apps/mobile/`.

Run: python tools/verify_source_zip.py [path/to/archive.zip]
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_ZIP = os.path.join(ROOT, "releases", "DNK-Radio-Source-v6.0.0.zip")

REQUIRED = [
    "GEMINI.md",
    "ARCHITECTURE.md",
    ".agents/rules/admin-isolation.md",
    ".agents/skills/security-audit/SKILL.md",
    ".agents/skills/build-vap-gift/SKILL.md",
    "apps/mobile/pubspec.yaml",
    "apps/mobile/lib/main.dart",
    "apps/mobile/lib/app.dart",
    "apps/mobile/lib/core/api/api_client.dart",
    "apps/mobile/lib/services/audio/live_audio_engine.dart",
    "apps/mobile/lib/features/live/live_room_page.dart",
    "apps/mobile/lib/features/chat/conversations_page.dart",
    "apps/mobile/lib/features/chat/dm_chat_page.dart",
    "apps/mobile/shaders/vap_alpha.frag",
    "apps/mobile/assets/audio/ui_tap.wav",
    "apps/mobile/android/app/build.gradle.kts",
    "apps/mobile/android/settings.gradle.kts",
    "apps/mobile/android/gradle.properties",
    "apps/edge-backend/wrangler.jsonc",
    "apps/edge-backend/src/index.ts",
    "apps/edge-backend/src/durable-objects/LiveRoomActor.ts",
    "apps/edge-backend/supabase/migrations/20261126000001_v6_superapp_schema_and_rls.sql",
    "apps/admin-portal/index.html",
    "apps/admin-portal/functions/_middleware.ts",
    "backend/package.json",
    "backend/src/main.ts",
    "backend/src/app.ts",
    "backend/src/db/migrations.ts",
    "tools/ci.mjs",
    "tools/build_release_hardened.mjs",
    "tools/package_source.py",
]

FORBIDDEN_NAMES = [
    ".env",
    ".dev.vars",
    "key.properties",
    ".jks",
    ".keystore",
    "local.properties",
    ".p12",
]

SECRET_PATTERNS = [
    (re.compile(r"sk-or-v1-[A-Za-z0-9]{20,}"), "OpenRouter key"),
    (re.compile(r"ts_[A-Za-z0-9]{24,}"), "TypeSafe key"),
    (re.compile(r"-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----"), "private key"),
    (re.compile(r"AKIA[0-9A-Z]{16}"), "AWS access key"),
    (re.compile(r"ghp_[A-Za-z0-9]{36}"), "GitHub token"),
    (re.compile(r"eyJhbGciOiJIUzI1NiJ9\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}"), "JWT"),
    (re.compile(r"storePassword\s*=\s*['\"][^'\"]{6,}['\"]"), "literal keystore password"),
    (re.compile(r"keyPassword\s*=\s*['\"][^'\"]{6,}['\"]"), "literal key password"),
]

MOBILE_FORBIDDEN = re.compile(r"thuyduy|chubosua|QA_AUTO_LOGIN_|SUPABASE_SERVICE_ROLE_KEY", re.IGNORECASE)

TEXT_EXT = {
    ".dart", ".ts", ".js", ".mjs", ".json", ".jsonc", ".yaml", ".yml", ".md",
    ".gradle", ".kts", ".properties", ".xml", ".html", ".css", ".py", ".sql",
    ".toml", ".txt", ".sh", ".ps1", ".kt", ".swift",
}


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", nargs="?", default=DEFAULT_ZIP)
    args = parser.parse_args()
    ZIP = args.zip

    if not os.path.exists(ZIP):
        print("FAIL: archive not found:", ZIP)
        sys.exit(1)

    print("Verifying", ZIP)
    print("=" * 66)

    missing_required: list[str] = []
    forbidden_found: list[str] = []
    secret_hits: list[tuple[str, str]] = []
    bad_members: list[str] = []
    total = 0
    raw_bytes = 0

    with zipfile.ZipFile(ZIP) as zf:
        bad = zf.testzip()
        if bad:
            bad_members.append(bad)

        names = zf.namelist()
        name_set = set(names)
        total = len(names)

        for req in REQUIRED:
            if req not in name_set:
                missing_required.append(req)

        for name in names:
            base = os.path.basename(name).lower()
            if base == ".env.example":
                continue
            for bad_name in FORBIDDEN_NAMES:
                if base == bad_name.lstrip(".") or base.endswith(bad_name):
                    forbidden_found.append(name)
                    break

        for name in names:
            ext = os.path.splitext(name)[1].lower()
            if ext not in TEXT_EXT:
                continue
            try:
                data = zf.read(name)
                raw_bytes += len(data)
                text = data.decode("utf-8", errors="ignore")
            except Exception:  # noqa: BLE001
                continue
            for pattern, label in SECRET_PATTERNS:
                if pattern.search(text):
                    secret_hits.append((name, label))
            if name.startswith("apps/mobile/") and not name.startswith("apps/mobile/test/") and MOBILE_FORBIDDEN.search(text):
                secret_hits.append((name, "forbidden admin/service identifier in apps/mobile"))

    print(f"  members            {total}")
    print(f"  text bytes         {raw_bytes / 1024 / 1024:.1f} MB")
    print(f"  corrupt members    {len(bad_members)}")
    print(f"  required missing   {len(missing_required)}")
    print(f"  forbidden names    {len(forbidden_found)}")
    print(f"  secret patterns    {len(secret_hits)}")

    ok = True
    if bad_members:
        ok = False
        print("\nCORRUPT:", bad_members[:10])
    if missing_required:
        ok = False
        print("\nMISSING REQUIRED FILES:")
        for m in missing_required:
            print("   ", m)
    if forbidden_found:
        ok = False
        print("\nFORBIDDEN FILES PRESENT:", forbidden_found[:20])
    if secret_hits:
        ok = False
        print("\nSECRET / ISOLATION VIOLATION:")
        for name, label in secret_hits[:20]:
            print(f"    {name}  <- {label}")

    with zipfile.ZipFile(ZIP) as zf:
        names = zf.namelist()
    tops: dict[str, int] = {}
    for name in names:
        top = name.split("/")[0] if "/" in name else "(root)"
        tops[top] = tops.get(top, 0) + 1
    print("\n  top-level layout:")
    for top, count in sorted(tops.items(), key=lambda kv: -kv[1]):
        print(f"    {top:<16} {count:4d} entries")

    size = os.path.getsize(ZIP)
    digest = hashlib.sha256(open(ZIP, "rb").read()).hexdigest()
    print(f"\n  size               {size / 1024 / 1024:.2f} MB")
    print(f"  sha256             {digest}")

    print("\n" + "=" * 66)
    print("READY TO SHIP" if ok else "NOT READY — fix the items above")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
