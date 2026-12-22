# economy/

Loaded when working in `economy/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's "Economy" section; slices are GitLab #29-#35, in order.

A world's money. Server only (a client is sent only its player's `Purse`), part of `WorldState.economy`; `Galaxy._clear_world`
starts a fresh one on a restart, because the new world's factions reuse the old faction IDs.

- **`Account`**: whole credits in an int64 (never fractions, never negative) for one owner: `PLAYER` (player
  ID, so a wallet outlives every character a player plays), `CHARACTER` (an NPC's pilot ID), `FACTION`, or
  `STATION` with a fund (`FUND_OPERATING`, `FUND_BUILD`), or `ESCROW` (an objective's posted reward, by
  objective ID; closed when it is over: `objectives/CLAUDE.md`).
- **`Ledger`**: the only thing that changes a balance. `account()` opens one on first ask; `mint` is money
  entering the world (logged from 0); `sink` money leaving it (logged to 0: hangar replacements and repairs);
  `transfer` moves it, logged, never overdrawing.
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
- **`EconomyTick`** (`Galaxy.economy_tick`, slice 4, #32): server only, apart from netfox ticks and physics.
  Game time is netfox's tick, so it stops with `EmptyPause`, carries on across saves and catches nothing up
  (a jump runs each zone once at most); no state to save. Each zone (by name, i of n) runs once a minute at
  offset i x period / n: its stations' `Production`, then `zone_ticked(zone, seconds)`, the hook for the rest
  of a zone's economy: `HangarUpkeep` (`ships/hangar_upkeep.gd`, #48) replaces lost based ships and repairs
  stored ones, charged to their home base's operating fund (a private ship: its owner). The world's run, at offset 0: `add_service`
  for connected players and objective expiry each minute, `run_period` (stipends, floors, tax, fresh allowances) every
  `minutes_per_budget` (60, a placeholder). Not while a world is built, loaded or taken down
  (`Galaxy.has_world`). Tests drive it with `advance_to(tick)`.
- **`Production`** (slice 4): a scene component on a station (`ea_trade_station.tscn` has one) running a
  recipe X4 style: a cycle starts only with every input in the hold and room for the outputs once the inputs
  are out, takes the inputs then, gives the outputs after `cycle_seconds`; a hold filled meanwhile keeps the
  finished cycle waiting (`HOLD_FULL`). Leftover time runs the next cycle. The scenario picks recipes
  (`ScenarioShip.production_recipes`, in module order; `WorldBuilder._set_up_economy`). Progress is saved
  (format 10, `object_production`): the inputs are gone, so restarting a cycle would lose them; a recipe
  changed since the save starts afresh. Market offers follow the hold, sent only on change.
- **`LifeSupport`** (slice 6b, #34; owner 2026-12-22; `Galaxy.life_support`, on `zone_ticked`): capital ships and
  stations (not small craft, not arenas) use `Good.need_per_crew_hour` x `Crew.max_crew` from their OWN hold;
  crews restock by trading. Out of one: short of supplies, production at half speed, a HUD warning to those
  aboard (`Purse.short_of`, `SupplyLabel`). Nothing stored: read from the hold, units due by the clock. A new
  world starts `SUPPLY_HOURS` (24, a placeholder) aboard. `SpaceObject.civilian_population` (Babylon 5's
  250,000) is fed by its planet market (`BodyEconomy.with_people`), else here.
- **Planets** (slice 5, #33): `BodyEconomy` (a Resource in `Scenario.bodies`, keyed by body ID, outside kepler):
  `civilian_population`, resource tags, unmodelled goods (B5's food). Demand = population x `Good.need_per_capita_hour`;
  supply = population x `Good.output_per_capita_hour` x efficiency (log10(pop) / log10(1e6)), only with the
  good's `resource_tag`. A station trades for one by `ScenarioShip.economy_body`; `WorldBuilder` gives its
  `Market` a `PlanetMarket` (`Market.planet`), run by the tick after Production: an exported good flows in up to
  the target (the station pays, `Ledger.sink`, as far as its fund goes), an imported one drains (its people pay,
  `Ledger.mint`: planets are the money source), at trader prices. Target = max(scenario's, stock_hours of net
  flow). Nothing new is saved (stock is the hold's; under a unit of flow is lost on a restart). Owner
  2026-12-21: Ganymede's food is the formula (farmland tag); Callisto's luxury foods a station recipe; Io's
  station is a depot with people. Numbers are placeholders.
- **Goods and recipes** (slice 2) are content: `Good` (volume per unit in m^3; base, min, max price for X4
  linear pricing, whole credits, min 1) and `Recipe` (inputs and outputs by good ID in whole units, cycle
  time in game seconds), `.tres` files in `content/goods/` and `content/recipes/`, listed under `[good]` and
  `[recipe]` in the manifest. Read them with `Content.registry.good(id)` / `.recipe(id)`; IDs are shared by
  every kind, so recipes are `make_*`. Prices and recipe amounts are placeholders.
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
  Selling what a goods contract wants also earns its reward (`_pay_contracts`, slice 6); a station sells none
  of a good it has a contract out for, or one load sold, bought back and sold again would drain the reward.
  A small ship kept in a hangar trades from there (hangars #49, `StoredHold`): `trade` with its ID, for a
  trader aboard the station who may use it (`AccessRules`), on its record's cargo. Trade and launch are
  exclusive by running whole on the main thread, the record the only copy (`StoredHold`'s doc).
- **`Purse`** (`Galaxy.purse`, slice 3): each player's own money, spendable faction budget, ship's cargo and
  the stored holds they may trade with (`holds`), sent to them alone on change. HUD: `BalanceLabel`, `TradeScreen` in `ui/hud/`.
- **Starting money** (`Scenario`, `WorldBuilder._set_up_economy`): `Ledger.open_with` mints only into an account
  not opened yet, so saves and respawns never get it twice. `Market.open` likewise puts `market_stock` only into a hold that
  didn't come from a save (`CargoHold.restored`).
- **Saves** (`saves/CLAUDE.md`, `EconomySave`, #42): real tables, filled from `to_data`/`from_data`; new state
  here needs a column or table there and a format step. Never JSON: it turns ints into floats (exact only to 2^53).
- Open: whoever flies a ship may sell its cargo into their own wallet (ships have no owner yet); no cap on a
  member's waiting requests; leadership succession (a leader who leaves sets `leader_id` to 0, stranding
  waiting requests); `Faction.leader_id` is a pilot ID, which a player who dies and spawns afresh loses;
  `Faction.add_member` moves a character without `leave_faction` (no severance, service left behind).
