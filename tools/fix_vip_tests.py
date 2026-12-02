"""Make the VIP tests derive their arithmetic from the live price.

The VIP suite was written for a 100-diamond gift:

    60 x 100 = 6000 base → crosses the 5000-point Bronze threshold
    wallet 50_000 - 6000 = 44_000
    a Bronze member pays 100 x 0.98 = 98

The catalogue's cheapest gift is now 199 and `solar` is 799, so every one of those
literals is wrong. Rather than hard-code 799 (which breaks at the next price change),
the tests now READ the price from the catalogue and compute the expected numbers —
which is also a stronger test: it proves the charge equals the advertised price.

Run: python tools/fix_vip_tests.py
"""
from __future__ import annotations

import io
import re
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\backend\test\vip.test.ts"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    # ---- helper: read a gift's price from the catalogue ----------------
    helper = '''
/** The advertised price of [code], read from the live catalogue. */
async function giftPrice(code: string): Promise<number> {
  const cat = expectOk(await server.api('GET', '/api/v1/gifts/catalog'), 'catalog');
  const gift = (cat.items as any[]).find((g) => g.code === code);
  assert.ok(gift, `gift ${code} must exist in the catalogue`);
  return Number(gift.diamonds);
}
'''
    if "async function giftPrice" not in s:
        idx = s.find("test(")
        s = s[:idx] + helper + "\n" + s[idx:]

    # ---- test 1: VIP points from gifting -------------------------------
    old1 = """  // 60 x 100 = 6000 base → crosses the 5000-point Bronze threshold in one go.
  const sent = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      body: { giftCode: 'solar', receiverId: dj.user.id, count: 60 },
    }),
    'combo gift',
  );"""
    new1 = """  // Buy enough copies to cross the 5000-point Bronze threshold, computed from the
  // ACTUAL price rather than assuming 100 diamonds each.
  const unit = await giftPrice('solar');
  const count = Math.ceil(5000 / unit) + 1;
  const before = expectOk(await server.api('GET', '/api/v1/wallet', { token: whale.accessToken }), 'wallet');
  const sent = expectOk(
    await server.api('POST', `/api/v1/rooms/${room.id}/gifts`, {
      token: whale.accessToken,
      body: { giftCode: 'solar', receiverId: dj.user.id, count },
    }),
    'combo gift',
  );"""
    assert s.count(old1) == 1, "vip test 1 head not found"
    s = s.replace(old1, new1, 1)

    # Balance assertion: compare against the computed charge, not a literal.
    s = s.replace(
        "  assert.equal(sent.balance, 44_000);",
        "  // The balance must fall by exactly what was charged (list price x count).\n"
        "  assert.equal(sent.balance, before.diamonds - unit * count);",
    )

    # ---- test 2: Bronze discount ---------------------------------------
    s = s.replace(
        "  assert.equal(sent.event.paidDiamonds, 98);",
        "  const solarPrice = await giftPrice('solar');\n"
        "  // Bronze = 2 % off, rounded the way the server rounds it.\n"
        "  assert.equal(sent.event.paidDiamonds, Math.round(solarPrice * 0.98));",
    )
    s = s.replace(
        "  assert.equal(sent.transaction.amount, -98);",
        "  assert.equal(sent.transaction.amount, -sent.event.paidDiamonds);",
    )

    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("vip.test.ts: arithmetic derives from the live catalogue price")
    print("\nNOTE: the remaining exact amounts are handled below if present.")


if __name__ == "__main__":
    main()
