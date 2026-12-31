#!/usr/bin/env python3
"""Economy report for an Into The Fire save (a SQLite file, e.g. saves/Firstones.sqlite).

Read-only: the save and its -wal/-shm files are copied to a temporary folder first, so a
running server's live write-ahead log is read correctly and the save is never touched.

Usage:
    python3 tools/economy_report.py SAVE.sqlite [--top N] [--csv DIR]

    --top N     rows per table (default 15)
    --csv DIR   also write each table as a CSV file in DIR

Sections: money by owner and fund, top balances, money flow by reason, flow between
accounts, cargo held by good and by place, production, objectives, faction audit.
Transfers older than the retention window are pruned by the game; transfer_checkpoints
keep their running totals, which the report prints separately.
"""

import argparse
import csv
import os
import re
import shutil
import sqlite3
import sys
import tempfile
from collections import Counter, defaultdict
from datetime import datetime, timezone

OWNER = {0: "player", 1: "character", 2: "faction", 3: "station", 4: "escrow"}


def copy_save(src: str, work: str) -> str:
    """Copy the save and any WAL/SHM files together; return the copy's path."""
    dst = os.path.join(work, os.path.basename(src))
    shutil.copy2(src, dst)
    for suffix in ("-wal", "-shm"):
        if os.path.exists(src + suffix):
            shutil.copy2(src + suffix, dst + suffix)
    return dst


def when(unix: int | None) -> str:
    if not unix:
        return "-"
    return datetime.fromtimestamp(unix, timezone.utc).strftime("%Y-%m-%d %H:%M UTC")


def normalise_reason(reason: str) -> str:
    """Group free-text reasons: drop counts and good IDs, keep the words."""
    text = re.sub(r"b5:[a-z_0-9]+", "<good>", reason or "(none)")
    text = re.sub(r"\b\d+\b", "#", text)
    return text.strip()


class Report:
    def __init__(self, top: int, csv_dir: str | None):
        self.top = top
        self.csv_dir = csv_dir
        if csv_dir:
            os.makedirs(csv_dir, exist_ok=True)

    def title(self, text: str) -> None:
        print(f"\n== {text}")

    def table(self, name: str, header: list[str], rows: list[tuple]) -> None:
        rows = rows[: self.top] if self.top else rows
        if not rows:
            print("  (none)")
        else:
            widths = [max(len(str(h)), *(len(str(r[i])) for r in rows)) for i, h in enumerate(header)]
            print("  " + "  ".join(str(h).ljust(widths[i]) for i, h in enumerate(header)))
            for r in rows:
                print("  " + "  ".join(str(v).rjust(widths[i]) if isinstance(v, (int, float)) else str(v).ljust(widths[i])
                                       for i, v in enumerate(r)))
        if self.csv_dir:
            with open(os.path.join(self.csv_dir, name + ".csv"), "w", newline="") as f:
                w = csv.writer(f)
                w.writerow(header)
                w.writerows(rows)


def run(db: sqlite3.Connection, rep: Report) -> None:
    q = lambda sql, *args: db.execute(sql, args).fetchall()

    meta = db.execute("select * from meta").fetchone()
    cols = [c[1] for c in db.execute("pragma table_info(meta)")]
    rep.title("World")
    for k, v in zip(cols, meta):
        print(f"  {k}: {when(v) if k == 'saved_unix' else v}")

    accounts = q("select id, owner_kind, owner_id, fund, balance from accounts")
    total = sum(a[4] for a in accounts)

    rep.title(f"Money held: {total:,} cr in {len(accounts)} accounts")
    by_owner = defaultdict(lambda: [0, 0])
    for _, kind, _, _, bal in accounts:
        by_owner[OWNER.get(kind, str(kind))][0] += 1
        by_owner[OWNER.get(kind, str(kind))][1] += bal
    rep.table("money_by_owner", ["owner", "accounts", "balance"],
              sorted(((k, v[0], v[1]) for k, v in by_owner.items()), key=lambda r: -r[2]))

    by_fund = defaultdict(lambda: [0, 0])
    for _, _, _, fund, bal in accounts:
        by_fund[fund or "-"][0] += 1
        by_fund[fund or "-"][1] += bal
    rep.table("money_by_fund", ["fund", "accounts", "balance"],
              sorted(((k, v[0], v[1]) for k, v in by_fund.items()), key=lambda r: -r[2]))

    rep.title("Largest balances")
    rep.table("top_balances", ["account", "owner", "owner_id", "fund", "balance"],
              sorted([(a[0], OWNER.get(a[1], str(a[1])), a[2], a[3] or "-", a[4]) for a in accounts],
                     key=lambda r: -r[4]))

    checkpoints = q("select count(*), coalesce(sum(total_in),0), coalesce(sum(total_out),0) from transfer_checkpoints")[0]
    transfers = q("select count(*), min(unix), max(unix) from transfers")[0]
    rep.title("Transfer history")
    print(f"  live transfers: {transfers[0]} (from {when(transfers[1])} to {when(transfers[2])})")
    print(f"  checkpointed accounts: {checkpoints[0]}, pruned in: {checkpoints[1]:,} cr, pruned out: {checkpoints[2]:,} cr")

    reasons = defaultdict(lambda: [0, 0])
    for amount, reason in q("select amount, reason from transfers"):
        key = normalise_reason(reason)
        reasons[key][0] += 1
        reasons[key][1] += amount
    rep.title("Money flow by reason (live transfers)")
    rep.table("flow_by_reason", ["reason", "count", "amount"],
              sorted(((k, v[0], v[1]) for k, v in reasons.items()), key=lambda r: -r[2]))

    pairs = q("""select from_id, to_id, count(*), sum(amount) from transfers
                 group by from_id, to_id order by sum(amount) desc""")
    owner_of = {a[0]: f"{OWNER.get(a[1], a[1])}:{a[2]}" for a in accounts}
    rep.title("Largest flows between accounts (live transfers)")
    rep.table("flow_pairs", ["from", "to", "count", "amount"],
              [(owner_of.get(f, f"#{f}"), owner_of.get(t, f"#{t}"), c, s) for f, t, c, s in pairs])

    cargo_rows = q("""select c.good_id, sum(c.units), count(distinct c.object_id) from object_cargo c
                      group by c.good_id order by sum(c.units) desc""")
    rep.title("Cargo held, by good")
    rep.table("cargo_by_good", ["good", "units", "holders"], cargo_rows)

    place_rows = q("""select o.name, o.kind, o.system, sum(c.units) from object_cargo c
                      join objects o on o.id = c.object_id
                      group by o.id order by sum(c.units) desc""")
    rep.title("Cargo held, by place")
    rep.table("cargo_by_place", ["place", "kind", "system", "units"], place_rows)

    prod = q("""select recipe, sum(running), count(*) from object_production group by recipe order by count(*) desc""")
    rep.title("Production modules")
    rep.table("production", ["recipe", "running", "modules"], prod)

    obj = q("""select o.state, count(*), coalesce(sum(r.reward),0), coalesce(sum(r.delivered),0), coalesce(sum(r.units),0)
               from objectives o left join objective_rewards r on r.objective_id = o.id group by o.state""")
    rep.title("Objectives")
    rep.table("objectives", ["state", "count", "reward", "delivered", "units"], obj)

    audit = q("select outcome, count(*), coalesce(sum(amount),0) from faction_audit group by outcome order by count(*) desc")
    rep.title("Faction audit")
    rep.table("faction_audit", ["outcome", "count", "amount"], audit)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("save", help="path to the save, e.g. saves/Firstones.sqlite")
    parser.add_argument("--top", type=int, default=15, help="rows per table (0 = all)")
    parser.add_argument("--csv", metavar="DIR", help="also write each table as CSV into DIR")
    args = parser.parse_args()

    if not os.path.exists(args.save):
        print(f"no such save: {args.save}", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory(prefix="itf-economy-") as work:
        copy = copy_save(args.save, work)
        db = sqlite3.connect(f"file:{copy}?mode=ro", uri=True)
        try:
            print(f"Economy report for {args.save}")
            run(db, Report(args.top, args.csv))
        finally:
            db.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
