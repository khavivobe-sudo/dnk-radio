"""Fix the two test files broken by the new required AppServices params.

## Cause

I added `flags` and `connectivity` as **required** constructor parameters of
`AppServices` when wiring the new infrastructure. Two widget tests construct
`AppServices(...)` directly and were not updated, so they fail with
`missing_required_argument`.

## The fix, and why not "make the params optional"

Making them optional would be the smaller edit but the wrong one: `AppServices` is the
app's dependency container, and a null flag set would silently disable every flag
check instead of failing loudly at the one place that builds it. Required params mean
a caller must decide — which is what caught these two tests.

So the tests pass real instances. They are cheap: `FeatureFlags()` resolves synchronously
from its compile-time defaults with no store, and `ConnectivityState` starts online with
no probe.

Run: python tools/fix_appservices_tests.py
"""
from __future__ import annotations

import io
import re
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\app\test"

FILES = ["community_test.dart", "social_v2_test.dart"]

IMPORTS = (
    "import 'package:dnk_radio/core/config/feature_flags.dart';\n"
    "import 'package:dnk_radio/core/state/connectivity_state.dart';\n"
)


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    for name in FILES:
        path = f"{ROOT}\\{name}"
        s = io.open(path, encoding="utf-8").read()
        orig = s

        # ---- imports ---------------------------------------------------
        if "feature_flags.dart" not in s:
            # Insert after the AppServices import when present, else after the first
            # package import.
            anchor = "import 'package:dnk_radio/core/app_services.dart';"
            if anchor in s:
                s = s.replace(anchor, anchor + "\n" + IMPORTS.rstrip(), 1)
            else:
                m = re.search(r"^import 'package:dnk_radio/[^']+';$", s, re.M)
                assert m, f"{name}: no package import to anchor on"
                s = s[: m.end()] + "\n" + IMPORTS.rstrip() + s[m.end() :]

        # ---- the constructor call -------------------------------------
        # Find `AppServices(` and insert the two arguments before its closing paren.
        idx = s.find("AppServices(")
        assert idx >= 0, f"{name}: AppServices(...) not found"
        depth = 0
        j = s.find("(", idx)
        end = None
        while j < len(s):
            if s[j] == "(":
                depth += 1
            elif s[j] == ")":
                depth -= 1
                if depth == 0:
                    end = j
                    break
            j += 1
        assert end is not None, f"{name}: unbalanced AppServices(...)"

        body = s[idx:end]
        if "flags:" not in body:
            # Preserve trailing comma style: insert before the final `)` with a
            # trailing comma on the previous argument.
            insert = (
                "\n      // Feature flags resolve synchronously from their compile-time\n"
                "      // defaults when no store is supplied, so no async setup is needed here.\n"
                "      flags: FeatureFlags(),\n"
                "      // Starts online with no probe: these tests do not exercise networking.\n"
                "      connectivity: ConnectivityState(),\n"
                "    "
            )
            body = body.rstrip()
            if not body.endswith(","):
                body += ","
            body = body + insert
            s = s[:idx] + body + s[end:]

        if s != orig:
            io.open(path, "w", encoding="utf-8", newline="").write(s)
            print(f"patched {name}")
        else:
            print(f"{name}: no change needed")


if __name__ == "__main__":
    main()
