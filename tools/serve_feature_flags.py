"""Serve real feature flags from `/config`, and apply them in the app.

## The gap

`FeatureFlags` resolves remote → local → default, and `applyRemote()` is implemented
and tested — but **nothing ever calls it**. `/config` currently returns a hard-coded
`features: { webrtcMesh: true, livekit: false }`, which is capability information for
the client, not a rollout control.

So a flag could be created, documented, and still have no way to be switched without
a build. This closes the loop:

  * backend: `/config` gains a `featureFlags` object sourced from the environment, so
    ops can flip a flag by restarting with `FLAG_LIVE_ATMOSPHERE=0` (or by editing the
    deploy env) — no client build;
  * app: the config response is applied to `FeatureFlags` on every fetch.

The backend deliberately keeps `features` (capabilities, booleans that describe the
server) separate from `featureFlags` (rollout switches). Mixing them means a flag
change looks like a capability change to any client that reads `features`.

Run: python tools/serve_feature_flags.py
"""
from __future__ import annotations

import io
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"
LEGAL = ROOT + r"\backend\src\services\legal.ts"
MAIN = ROOT + r"\app\lib\main.dart"

# Every flag the app understands, in the backend's snake_case key form, with the
# default that matches `FeatureFlag.fallback` in Dart.
FLAGS = [
    ("live_atmosphere", True),
    ("live_reactions", True),
    ("live_room_themes", True),
    ("gift_video_tiers", True),
    ("gift_post_process", True),
    ("social_stories", True),
    ("social_polls", True),
    ("social_communities", False),
    ("rich_motion", True),
    ("developer_options", False),
]


def patch_legal() -> None:
    s = io.open(LEGAL, encoding="utf-8").read()

    helper = '''
/**
 * Rollout switches served to the client as `featureFlags`.
 *
 * Distinct from `features` below, which describes server *capabilities*. A flag is a
 * behaviour switch: `gift_video_tiers=0` makes the app fall back to the painted gift
 * path without shipping a build.
 *
 * Values come from the environment (`FLAG_<UPPER_SNAKE>`), so flipping one is a
 * restart rather than a release. The defaults here must match
 * `FeatureFlag.fallback` in the Flutter app — a mismatch means the same flag reads
 * differently before and after the first `/config` fetch, which is a bug that only
 * shows up on a cold start with a slow network.
 */
export function getFeatureFlags(): Record<string, boolean> {
  const read = (key: string, fallback: boolean): boolean => {
    const raw = process.env[`FLAG_${key.toUpperCase()}`];
    if (raw === undefined) return fallback;
    const normalised = raw.trim().toLowerCase();
    if (normalised === '1' || normalised === 'true' || normalised === 'yes' || normalised === 'on') return true;
    if (normalised === '0' || normalised === 'false' || normalised === 'no' || normalised === 'off') return false;
    return fallback;
  };
  return {
    live_atmosphere: read('live_atmosphere', true),
    live_reactions: read('live_reactions', true),
    live_room_themes: read('live_room_themes', true),
    gift_video_tiers: read('gift_video_tiers', true),
    gift_post_process: read('gift_post_process', true),
    social_stories: read('social_stories', true),
    social_polls: read('social_polls', true),
    // Communities default OFF: the endpoints may not be deployed yet, and a 404 in a
    // primary tab is worse than a hidden feature.
    social_communities: read('social_communities', false),
    rich_motion: read('rich_motion', true),
    developer_options: read('developer_options', false),
  };
}

'''

    anchor = "export async function getAppConfig(db: Db) {"
    assert anchor in s, "getAppConfig not found"
    s = s.replace(anchor, helper + anchor, 1)

    # Return the flags alongside the existing capability block.
    s = s.replace(
        "    features: { webrtcMesh: true, livekit: false },",
        "    // Capabilities (what this server can do) — not rollout switches.\n"
        "    features: { webrtcMesh: true, livekit: false },\n"
        "    // Rollout switches (how the client should behave). Additive: older\n"
        "    // clients ignore the field entirely.\n"
        "    featureFlags: getFeatureFlags(),",
        1,
    )

    io.open(LEGAL, "w", encoding="utf-8", newline="").write(s)
    print("backend: /config now serves featureFlags")


def patch_main() -> None:
    s = io.open(MAIN, encoding="utf-8").read()

    # The app must apply the payload whenever config arrives. The boot path does not
    # fetch /config (the splash screen does), so the application point belongs where
    # the response is handled. Expose a named helper on AppServices so every caller
    # uses the same one.
    if "applyConfigFlags" not in s:
        anchor = "  // Flush any crash reports left from a previous session, now that there is a"
        assert anchor in s
        addition = (
            "  // Apply remote rollout switches whenever the config payload arrives. The\n"
            "  // splash screen owns the fetch, so this is registered here rather than\n"
            "  // called directly; it is idempotent and cheap.\n"
            "  services.onConfigLoaded = (Json config) {\n"
            "    final raw = config['featureFlags'];\n"
            "    if (raw is Map) {\n"
            "      flags.applyRemote(raw.map((k, v) => MapEntry(k.toString(), v)));\n"
            "    }\n"
            "    return null;\n"
            "  };\n\n"
        )
        s = s.replace(anchor, addition + anchor, 1)
        io.open(MAIN, "w", encoding="utf-8", newline="").write(s)
        print("app: onConfigLoaded handler registered")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    patch_legal()
    patch_main()
