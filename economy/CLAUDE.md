# economy/

Loaded when working in `economy/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's "Economy" section; slices are GitLab #29-#35, in order.

A world's money. Server only (a client is sent only its player's `Purse`), part of `WorldState.economy`; `Galaxy._clear_world`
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
  freely. `leave_faction` pays severance
  ((rank + 1) x rate x hours of online service); the wallet stays the player's.
- **History**, for the leader only (owner 2026-12-21: two lists): `audit` (every spend a member tried, and how
  it ended) and `statement` (every credit in or out of the treasury). Both hand a page (the newest first, pages
  back by `seq`) to a callback, later: saved rows are read from the world's database on its writer thread,
  unsaved ones added from memory. `Ledger.entries()` is only what the save doesn't have yet. A world never
  saved keeps it all in memory.
- **Tick-driven entry points**: `run_period` (stipends, floors, tax, fresh allowances) and `add_service`
  (online time). The economy tick (slice 4, once a minute, server only) will call them; nothing does yet,
  and tests call them by hand.
- **Goods and recipes** (slice 2) are content: `Good` (volume per unit in m^3; base, min, max price for X4
  linear pricing, whole credits, min 1) and `Recipe` (inputs and outputs by good ID in whole units, cycle
  time in game seconds), `.tres` files in `content/goods/` and `content/recipes/`, listed under `[good]` and
  `[recipe]` in the manifest. Read them with `Content.registry.good(id)` / `.recipe(id)`; IDs are shared by
  every kind, so recipes are `make_*`. Prices and recipe amounts are placeholders. Nothing runs recipes yet.
- **`CargoHold`** (slice 2): a `SpaceObjectComponent` on ships and stations, one pool of `capacity_m3` shared
  by every good, whole units, `add` puts in as many as fit and returns how many. It has no owner: the cargo
  is its object's owner's. Server only: clients see a ship's through `Purse`, a station's through `Market`; on a connected client `add`, `remove` and
  `set_target` refuse with an error (a check for mistakes, not a defence: only server code may call them).
  Holds a per-good target stock for slice 3 pricing (`set_target`, a wish, not a cap).
  Saved with its object (`contents`, `restore`; `saves/CLAUDE.md`), never its targets. A good whose mod is gone
  is kept for the next save but takes no room and isn't in `goods()`.
  Every `SpaceObject` has one (`object.cargo`, made on first ask or entering the tree; a scene's own `CargoHold` node is
  adopted); size it with the root's `cargo_capacity_m3` (owner, 2026-12-21): 0 is no hold (`exists()`), -1 infinite.
  Starfury 0.5 m³. An asteroid's ore is its cargo.
- **`Market`** (slice 3): a component beside a station's `CargoHold`. Trades the goods the hold has a target for;
  each unit is priced at the stock it moves, so buying and selling back gains nothing. Its offers are its
  component state, so they reach only clients that know the station, on change; `stock`, `price` and the quotes
  work on both sides. `trade` is the server's: the pilot of a ship held at the station's dock
  (`CapitalDocking`), not hostile, whole or not at all, refused if the total got worse than the one shown. A
  wallet or a faction budget pays (`Economy.may_spend` first: an approval request would later pay for cargo
  never loaded). The station's side is its operating fund, as are docking fees (ships with a hold only).
  Fighters are taken aboard and freed when they dock, so they can't trade.
- **`Purse`** (`Galaxy.purse`, slice 3): each player's own money, spendable faction budget and ship's cargo, sent
  to them alone on change. HUD: `BalanceLabel`, `TradeScreen` in `ui/hud/`.
- **Starting money** (`Scenario`, `WorldBuilder._set_up_economy`): `Ledger.open_with` mints only into an account
  not opened yet, so saves and respawns never get it twice. `Market.open` likewise puts `market_stock` only into a hold that
  didn't come from a save (`CargoHold.restored`).
- **Saves** (`saves/CLAUDE.md`, `EconomySave`, #42): real tables, filled from `to_data`/`from_data`; new state
  here needs a column or table there and a format step. Never JSON: it turns ints into floats (exact only to 2^53).
- Open: whoever flies a ship may sell its cargo into their own wallet (ships have no owner yet); no cap on a
  member's waiting requests; leadership succession (a leader who leaves sets `leader_id` to 0, stranding
  waiting requests); `Faction.leader_id` is a pilot ID, which a player who dies and spawns afresh loses;
  `Faction.add_member` moves a character without `leave_faction` (no severance, service left behind).
