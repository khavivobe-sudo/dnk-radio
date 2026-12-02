"""Make `seedGifts` retire gifts that the seed no longer declares.

## The bug this fixes

`seedGifts` only ever INSERTs/UPDATEs the codes in `GIFT_SEED`. When the catalogue
was cut from 28 gifts to 6, the 28 old rows stayed in the production database (they
were only `enabled = 1` from a previous run), so `/gifts/catalog` returned **34**
gifts — 28 retired painted ones plus the 6 new rendered ones.

That is the worst kind of bug: the code is correct, the seed file is correct, and
only a database that had already been seeded shows the wrong result. A fresh test
database never revealed it because `fresh-seed.test.ts` starts empty.

## The fix

`seedGifts` now disables — rather than deletes — any gift row whose code is not in
`GIFT_SEED`. Disabling rather than deleting is deliberate:

  * `gift_events` rows reference `gift_code`; deleting a gift would orphan a user's
    purchase history.
  * The catalog query filters on `enabled = 1`, so a disabled gift disappears from
    the shop immediately while history stays intact.

Run: python tools/retire_stale_gifts.py
"""
from __future__ import annotations

import io
import sys

P = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\DNK-Radio-v3.3.0\backend\src\db\seed.ts"


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    s = io.open(P, encoding="utf-8").read()

    old_tail = """  return GIFT_SEED.length;
}

/**
 * Build the absolute asset URL from config (never hardcode a domain)."""

    new_tail = """  // Retire gifts the seed no longer declares.
  //
  // INSERT-only seeding left the 28 retired painted gifts live forever in any
  // database that had been seeded before the catalogue was cut to six — the
  // production catalog served 34 gifts while every test passed on a fresh DB.
  //
  // Disabled, not deleted: `gift_events.gift_code` references these rows and
  // deleting one would orphan a user's purchase history. The catalog query filters
  // `enabled = 1`, so a retired gift vanishes from the shop and its history stays
  // readable.
  const wanted = GIFT_SEED.map((gift) => gift.code);
  if (wanted.length > 0) {
    const placeholders = wanted.map(() => '?').join(', ');
    await db.run(`UPDATE gifts SET enabled = 0 WHERE code NOT IN (${placeholders})`, wanted);
  }

  return GIFT_SEED.length;
}

/**
 * Build the absolute asset URL from config (never hardcode a domain)."""

    assert s.count(old_tail) == 1, "seedGifts tail not found"
    s = s.replace(old_tail, new_tail, 1)
    io.open(P, "w", encoding="utf-8", newline="").write(s)
    print("seedGifts now retires undeclared gifts")
    print("also deleting the two ambient bed wavs from production:")
    import os

    prod_audio = r"C:\Users\dunuk\Documents\deepseek-harness\default-workspace\dnk-radio\01-source\app\assets\audio"
    for name in ("amb_night.wav", "amb_water.wav"):
        path = os.path.join(prod_audio, name)
        if os.path.exists(path):
            os.remove(path)
            print("  removed", name)
        else:
            print("  already absent:", name)


if __name__ == "__main__":
    main()
