"""Package the DNK Radio v6.0 Monorepo source tree, excluding secrets and build output.

Builds an explicit allow-list across `apps/mobile`, `apps/edge-backend`,
`apps/admin-portal`, `backend`, `.agents`, `tools`, `gift-assets`, and `docs`,
verifies zero secret files reached staging, and writes
`releases/DNK-Radio-Source-v7.0.0.zip` inside the workspace.

Run: python tools/package_source.py
"""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import sys
import time
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RELEASES_DIR = os.path.join(ROOT, "releases")
STAGE = os.path.join(RELEASES_DIR, ".stage_source")

# The release pipeline (`tools/build_release_v7.mjs`) drives this script and can
# retarget the archive name; the standalone invocation keeps the v7 defaults so a
# hand-run produces the same file the pipeline would.
VERSION = os.environ.get("DNK_SOURCE_VERSION", "v7.0.0")
OUT_NAME = os.environ.get("DNK_SOURCE_OUT", f"DNK-Radio-Source-{VERSION}.zip")
OUT_ZIP = os.path.join(RELEASES_DIR, OUT_NAME)

INCLUDE_DIRS = [
    "apps/mobile/lib",
    "apps/mobile/test",
    "apps/mobile/assets",
    "apps/mobile/shaders",
    "apps/mobile/android/app/src",
    "apps/mobile/android/gradle/wrapper",
    "apps/mobile/ios",
    "apps/mobile/web",
    "apps/edge-backend/src",
    "apps/edge-backend/supabase",
    "apps/edge-backend/test",
    "apps/admin-portal/functions",
    "apps/admin-portal/src",
    "apps/admin-portal/test",
    "backend/src",
    "backend/test",
    "backend/scripts",
    ".agents/rules",
    ".agents/skills",
    "tools",
    "gift-assets",
    "docs",
]

INCLUDE_FILES = [
    "GEMINI.md",
    "ARCHITECTURE.md",
    "apps/mobile/pubspec.yaml",
    "apps/mobile/pubspec.lock",
    "apps/mobile/analysis_options.yaml",
    "apps/mobile/README.md",
    "apps/mobile/android/build.gradle.kts",
    "apps/mobile/android/settings.gradle.kts",
    "apps/mobile/android/gradle.properties",
    "apps/mobile/android/app/build.gradle.kts",
    "apps/mobile/android/app/proguard-rules.pro",
    "apps/mobile/android/gradlew",
    "apps/mobile/android/gradlew.bat",
    "apps/edge-backend/package.json",
    "apps/edge-backend/tsconfig.json",
    "apps/edge-backend/wrangler.jsonc",
    "apps/admin-portal/index.html",
    "apps/admin-portal/styles.css",
    "apps/admin-portal/package.json",
    "apps/admin-portal/_headers",
    "backend/package.json",
    "backend/package-lock.json",
    "backend/Dockerfile",
    "backend/.dockerignore",
    "backend/railway.json",
    "backend/.env.example",
]

SECRET_PATTERNS = [
    ".env",
    ".dev.vars",
    "key.properties",
    ".jks",
    ".keystore",
    "local.properties",
    ".p12",
    "google-services.json",
    "GoogleService-Info.plist",
]

EXCLUDE_FRAGMENTS = [
    "/build/",
    "\\.dart_tool\\",
    "/.dart_tool/",
    "/.gradle/",
    "/node_modules/",
    "node_modules",
    "/Pods/",
    "/.symlinks/",
    "/Flutter/ephemeral/",
    ".bak",
    "/.idea/",
    "/.vscode/",
    "__pycache__",
    "/test/video/",
    "/test/failures/",
    "/assets/audio_backup_orig/",
    "/backend/data/",
    "/releases/",
]

# Matches our build-vap-gift R2/GPU cap (6 MB max per bundled asset).
MAX_FILE_BYTES = 6 * 1024 * 1024

EXCLUDE_NAMES = {
    "dnk.db", "dnk.db-wal", "dnk.db-shm",
    ".DS_Store", "Thumbs.db",
}

TEXT_EXT = {
    ".dart", ".ts", ".js", ".mjs", ".json", ".jsonc", ".yaml", ".yml", ".md",
    ".gradle", ".kts", ".properties", ".xml", ".html", ".css", ".py", ".sql",
    ".toml", ".txt", ".sh", ".ps1", ".kt", ".swift", ".plist",
}


def should_skip(path: str) -> bool:
    low = path.lower().replace("\\", "/")
    rel_low = os.path.relpath(path, ROOT).lower().replace("\\", "/")
    if any(frag.replace("\\", "/").strip("/") in rel_low.split("/") or frag.replace("\\", "/") in f"/{rel_low}/" for frag in EXCLUDE_FRAGMENTS):
        return True
    name = os.path.basename(path)
    if name in EXCLUDE_NAMES:
        return True
    return False


def is_secret(name: str) -> bool:
    low = name.lower()
    if low == ".env.example":
        return False
    return any(low.endswith(p) or low == p.lstrip(".") for p in SECRET_PATTERNS)


def copy_tree(rel: str, stats: dict) -> None:
    src = os.path.join(ROOT, rel)
    dst = os.path.join(STAGE, rel)
    if not os.path.exists(src):
        stats["missing"].append(rel)
        return
    count = 0
    for dirpath, dirnames, filenames in os.walk(src):
        dirnames[:] = [d for d in dirnames if not should_skip(os.path.join(dirpath, d))]
        for fn in filenames:
            full = os.path.join(dirpath, fn)
            if should_skip(full) or is_secret(fn):
                stats["skipped"] += 1
                continue
            if os.path.getsize(full) > MAX_FILE_BYTES:
                stats.setdefault("oversized", []).append(
                    (os.path.relpath(full, ROOT), os.path.getsize(full))
                )
                stats["skipped"] += 1
                continue
            target = os.path.join(dst, os.path.relpath(full, src))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(full, target)
            count += 1
    stats["files"] += count
    print(f"  {rel:<38} {count:4d} files")


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    print(f"Staging DNK Radio {VERSION} Monorepo Source Tree")
    print("=" * 66)

    os.makedirs(RELEASES_DIR, exist_ok=True)
    if os.path.exists(STAGE):
        shutil.rmtree(STAGE)
    os.makedirs(STAGE, exist_ok=True)

    stats = {"files": 0, "skipped": 0, "missing": [], "oversized": []}

    try:
        for rel in INCLUDE_DIRS:
            copy_tree(rel, stats)

        for rel in INCLUDE_FILES:
            src = os.path.join(ROOT, rel)
            if not os.path.exists(src):
                stats["missing"].append(rel)
                continue
            if is_secret(os.path.basename(rel)):
                continue
            dst = os.path.join(STAGE, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)
            stats["files"] += 1
            print(f"  {rel:<38}    1 file")

        leaks = []
        for dirpath, _dirnames, filenames in os.walk(STAGE):
            for fn in filenames:
                if is_secret(fn):
                    leaks.append(os.path.relpath(os.path.join(dirpath, fn), STAGE))
        if leaks:
            print("\nFATAL: secrets reached the staging directory:")
            for leak in leaks:
                print("  ", leak)
            sys.exit(1)
        print("\nSecret scan: clean (0 files matched)")

        manifest = {
            "name": "DNK Radio - Live Radio Social Super-App",
            "version": VERSION.lstrip("v"),
            "buildNumber": 70,
            "packagedAt": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
            "fileCount": stats["files"],
            "missing": stats["missing"],
            "excluded": {
                "secrets": SECRET_PATTERNS,
                "generated": EXCLUDE_FRAGMENTS,
            },
            "contents": INCLUDE_DIRS + INCLUDE_FILES,
        }
        with open(os.path.join(STAGE, "PACKAGE.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh, indent=2, ensure_ascii=False)

        if os.path.exists(OUT_ZIP):
            os.remove(OUT_ZIP)
        total_raw = 0
        with zipfile.ZipFile(OUT_ZIP, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
            for dirpath, _dirnames, filenames in os.walk(STAGE):
                for fn in filenames:
                    full = os.path.join(dirpath, fn)
                    arc = os.path.relpath(full, STAGE).replace("\\", "/")
                    zf.write(full, arc)
                    total_raw += os.path.getsize(full)

        size = os.path.getsize(OUT_ZIP)
        digest = hashlib.sha256(open(OUT_ZIP, "rb").read()).hexdigest()

        print("\n" + "=" * 66)
        print(f"  output      {OUT_ZIP}")
        print(f"  files       {stats['files'] + 1}")
        print(f"  raw         {total_raw / 1024 / 1024:.1f} MB")
        print(f"  zipped      {size / 1024 / 1024:.1f} MB")
        print(f"  sha256      {digest}")
        if stats["missing"]:
            print(f"  missing     {stats['missing']}")
        if stats["oversized"]:
            print(f"  oversized   {len(stats['oversized'])} file(s) skipped:")
            for name, sz in stats["oversized"][:10]:
                print(f"      {name}  ({sz / 1024 / 1024:.1f} MB)")

        ext_counts: dict[str, int] = {}
        for dirpath, _dirnames, filenames in os.walk(STAGE):
            for fn in filenames:
                ext = os.path.splitext(fn)[1].lower()
                if ext in TEXT_EXT:
                    ext_counts[ext] = ext_counts.get(ext, 0) + 1
        print("\n  by type:")
        for ext, n in sorted(ext_counts.items(), key=lambda kv: -kv[1])[:8]:
            print(f"    {ext:<12} {n:4d} files")
    finally:
        if os.path.exists(STAGE):
            shutil.rmtree(STAGE, ignore_errors=True)


if __name__ == "__main__":
    main()
