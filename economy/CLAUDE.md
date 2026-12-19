# economy/

Loaded when working in `economy/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's "Economy" section; slices are GitLab #29-#35, in order.

A world's money. Server only (not sent to clients yet), part of `WorldState.economy`; `Galaxy._clear_world`
starts a fresh one on a restart, because the new world's factions reuse the old faction IDs.

- **`Account`**: whole credits in an int64 (never fractions, never negative) for one owner: `PLAYER` (player
  ID, so a wallet outlives every character a player plays), `CHARACTER` (an NPC's pilot ID), `FACTION`, or
  `STATION` with a fund (`FUND_OPERATING`, `FUND_BUILD`).
- **`Ledger`**: the only thing that changes a balance. `account()` opens one on first ask; `mint` is money
  entering the world (logged from 0); `transfer` moves it, logged, never overdrawing. Escrow (slice 6) will
  add a held amount that `transfer` must leave alone: put it on `Account` and check it in `transfer`.
- **`Economy`**: the rules, with people passed in as `Character`s (rank, faction, leader by `pilot_id` as
  `Faction.leader_id` is). Only members spend a treasury (`spend`), so nobody spends a parent's directly:
  money moves along the faction tree only by stipend (down, plus a floor top-up for NPC factions) and tax
  (up). Spending needs `min_rank`, stays within a per-period allowance per member (keyed by wallet, so a
  respawn doesn't reset it), and waits for the leader (`approve`/`deny`) above a threshold; the leader spends
  freely. Every try is in an audit only the leader reads. `leave_faction` pays severance
  ((rank + 1) x rate x hours of online service); the wallet stays the player's.
- **Tick-driven entry points**: `run_period` (stipends, floors, tax, fresh allowances) and `add_service`
  (online time). The economy tick (slice 4, once a minute, server only) will call them; nothing does yet,
  and tests call them by hand.
- **Saves**: `to_data`/`from_data` (`Economy`, `Ledger`, `Account`) round-trip through `var_to_bytes` and
  `var_to_str` with int64 intact. Don't use JSON: it turns ints into floats (exact only to 2^53).
- Open: the ledger log and audits grow without end (trim or archive with the save format); no cap on a
  member's waiting requests; leadership succession (a leader who leaves sets `leader_id` to 0, stranding
  waiting requests); `Faction.leader_id` is a pilot ID, which a player who dies and spawns afresh loses;
  `Faction.add_member` moves a character without `leave_faction` (no severance, service left behind).
