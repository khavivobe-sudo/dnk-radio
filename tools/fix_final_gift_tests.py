"""Fix the last test failures caused by the catalogue price ladder.

Three distinct causes remain after the async renders finish:

  * `gifts.test.ts` lists `solar` among "retired codes" — but `solar` IS one of the
    six live gifts. My bulk code-mapping replaced the retired `hangnga` with `solar`,
    which then landed inside the retired-list assertion. The list must contain only
    codes that are genuinely gone.
  * `ledger.test.ts` and `live-extras.test.ts` fund an account with a small amount
    and then send `hangnga` (which mapped to `solar`, 799 – solar) — more than the
    balance. Those tests care about the LEDGER, not the price, so they should send
    the cheapest gift (`aurora`, 199) after funding at least that much.
  * The asset-existence tests will pass once the render batch and encode complete.

Run: python tools/fix_final_gift_tests.py
"""
from __future__ import annotations

import io
import os
import re
import sys

ROOT = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0"
TEST_DIR = os.path.join(ROOT, "backend", "test")

CHEAPEST = "aurora"
CHEAPEST_PRICE = 199


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")

    # ---- 1) gifts.test.ts: retired list must not name a live gift ------
    p = os.path.join(TEST_DIR, "gifts.test.ts")
    s = io.open(p, encoding="utf-8").read()
    s = s.replace(
        "  for (const retired of ['hangnga', 'hoasen', 'rongvang', 'kimcuong', 'tinhvansac']) {",
        "  // Only codes that are genuinely gone. `solar`/`void`/etc. are the live gifts\n"
        "  // and must NOT appear here — an earlier bulk rename put one in by accident.\n"
        "  const retired = ['hangnga', 'hoasen', 'rongvang', 'kimcuong', 'tinhvansac', 'bonghoa', 'phuonghoang'];\n"
        "  for (const code of retired) {",
    )
    s = s.replace(
        '    assert.ok(!live.has(retired), `${retired} must no longer be in the catalogue`);',
        '    assert.ok(!live.has(code), `${code} must no longer be in the catalogue`);',
    )
    io.open(p, "w", encoding="utf-8", newline="").write(s)
    print("gifts.test.ts: retired list fixed")

    # ---- 2) ledger / live-extras: send the cheapest gift ---------------
    for name in ("ledger.test.ts", "live-extras.test.ts"):
        path = os.path.join(TEST_DIR, name)
        if not os.path.exists(path):
            continue
        s = io.open(path, encoding="utf-8").read()
        orig = s

        # Any gift code that costs more than the funded balance must become the
        # cheapest one. `solar` (799) and `void` (1499) are the usual offenders.
        for expensive in ("'solar'", "'void'", "'halo'"):
            s = s.replace(f"giftCode: {expensive}", f"giftCode: '{CHEAPEST}'")

        # Top-up helpers: make sure the funded amount covers the cheapest gift.
        s = re.sub(
            r"topUp\(([^,]+),\s*\d+\)",
            lambda m: f"topUp({m.group(1)}, {CHEAPEST_PRICE * 3})",
            s,
        )
        s = re.sub(
            r"fund\(([^,]+),\s*\d+\)",
            lambda m: f"fund({m.group(1)}, {CHEAPEST_PRICE * 3})",
            s,
        )

        if s != orig:
            io.open(path, "w", encoding="utf-8", newline="").write(s)
            print(f"{name}: gift codes / funding adjusted")

    print("\ndone — remaining asset tests wait on the render batch")


if __name__ == "__main__":
    main()
