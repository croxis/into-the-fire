# economy/

Loaded when working in `economy/`. Project-wide rules are in the top-level `CLAUDE.md`. Design: the design
doc's "Economy" section; slices are GitLab #29-#35, in order. How each class works is in its doc comment;
this file keeps the map, the rules, the owner's decisions and what is open.

A world's money. Server only, part of `WorldState.economy`; `Galaxy._clear_world` starts a fresh one on a
restart, because the new world's factions reuse the old faction IDs.

## Rules

- Credits are whole, in an int64: never fractions, never negative, never through JSON (it turns ints into
  floats, exact only to 2^53).
- Only `Ledger` changes a balance: `transfer` moves money, `mint` brings it into the world, `sink` takes it out.
- Everything is checked before anything moves, and a client's numbers are only compared, never trusted: a quote
  that got worse is refused. Ask `Economy.may_spend` before a purchase: `spend` over the approval limit leaves a
  request that would later pay for something never handed over. Cargo has its own: `buy_cargo`.
- Cargo belongs to whoever paid for it, and the profit is shared (#97, owner 2026-12-27/28):
  `documentation/trading_shares.md`. Goods bought, sold or found go through `CargoHold.put`/`take` (lots with a payer
  and a cost); `add`/`remove` are for stock and supplies.
- New state needs a column or table in `EconomySave` or `ObjectSave` and a format step (`saves/CLAUDE.md`).
- Starting money and stock go in once: `Ledger.open_with` and `Market.open` skip what a save already had.

## The pieces

- **`Account`**: `PLAYER` (by player ID, so a wallet outlives characters, as do a player's own ships and
  crew-list places: `ShipOwnership.owner_player_id`, owner 2026-12-22), `CHARACTER` (an NPC's pilot ID),
  `FACTION`, `STATION` (operating and build funds), `ESCROW` (an objective's reward, `objectives/CLAUDE.md`).
- **`Economy`**: the rules for faction money. Only members spend a treasury; money moves along the faction tree
  only by stipend (down, from the parent or the giver it names) and tax (up). A scenario's stipend goes in with
  `open_stipend`, which pays the first at once and only once (#112). Allowances (spending limits) and service are keyed by wallet, so a respawn doesn't reset
  them. Only the leader reads `audit` and `statement` (owner 2026-12-21: two lists).
- **`EconomyTick`** (`Galaxy.economy_tick`, #32): each zone once a minute of game time, staggered; then
  `zone_ticked(zone, seconds)`, the hook for the rest of a zone's economy (`LifeSupport`, `HangarUpkeep`). It has
  no state to save, catches nothing up, and stops with `EmptyPause`. Tests drive it with `advance_to(tick)`.
- **`Production`** (#32): a station's module running one `Recipe`, X4 style; the scenario picks recipes
  (`ScenarioShip.production_recipes`, in module order). Its progress is saved: the inputs are already gone.
- **`LifeSupport`** (#34, owner 2026-12-22): capital ships and stations use supplies from their OWN hold, by
  full crew; not small craft, not arenas. Crews restock by trading. Short of one: production at half speed and a
  HUD warning.
- **`BodyEconomy`, `PlanetMarket`** (#33): a planet's supply and demand from its population, traded only at its
  station (`ScenarioShip.economy_body`). Goods come and go in hourly batches with no money (owner 2026-12-30), so
  colonies bring in none: a station lives by its traders, freight and grants. Owner 2026-12-21: Ganymede's food is the
  formula (farmland tag), Callisto's luxury foods a station recipe, Io's station a depot with people.
- **`TimedFreight`, `StationGrants`** (#73, owner 2026-12-24): goods between the Sandbox's moons with no ship to see,
  and the Earth Alliance's money for Io, which deals in every good. Why and numbers: `documentation/cargo_design.md`.
- **`RepairParts`** (`ship_systems/hangars/`, owner 2026-12-25): repairs use Machined Parts from the repairer's own hold, and wait without.
- **`Good`, `Recipe`** (#30): content in `content/goods/` and `content/recipes/`, read with
  `Content.registry.good(id)` / `.recipe(id)`. IDs are shared by every kind, so recipes are `make_*`.
- **`CargoHold`** (#30): one pool of m³ on every `SpaceObject` (`object.cargo`), a node in
  `ships/space_object.tscn` that every object scene inherits, sized by its `capacity_m3` (owner 2026-12-22; set it
  there, never add a second one): 0 is no hold, -1 infinite. Cargo in no lot is its object's owner's. Clients see
  a ship's through `Purse`, a station's through `Market`. A target is a wish, not a cap.
  Damaged cargo ships dump theirs (#62): `documentation/dumped_cargo.md`.
- **`Market`** (#31): a station's trade in the goods its hold has a target for, each unit priced at the stock it
  moves. A trader is at the helm of a ship docked there, or aboard with a stored ship they may use
  (`StoredHold`, #49). Docking fees go to the operating fund. It sells none of a good it has a goods contract
  out for: one load sold, bought back and sold again would drain the reward. NPC cargo runs (#63) use `trade_for`
  (the shuttle's home station's fund pays and earns; a trading company's treasury: `trade_from`) and `move_own` (its own goods at home: no money).
- **The Raider carrier's `Market`** (#77, owner 2026-12-25): a flat half price (`pays_share`), a small `markup`, its own side
  only, no reserve. Half is never above a station's lowest price: keep it so, or buying there to sell here makes money.
  `documentation/cargo_design.md`.
- **Ship sales** (#35 7c, owner 2026-12-22): `ShipSales` (`ship_systems/hangars/`), at a station's `ShipVendor` console. Stock above
  `ScenarioShip.keep_in_stock` (not saved: reapplied each boot) is for sale at `hull_price`; wallet: theirs,
  faction budget: the faction's. A ship with `Ship.sells_ships` (the Raider carrier) sells too, to its own side. Sold back for 75% less damage, the station's again. No salaries: patrol pay
  (`objectives/CLAUDE.md`).
- **`KillPay`, `EscortPay`** (#76, owner 2026-12-24): the top faction's treasury pays for destroying hostiles, by damage done
  (`Ship.damage_log`; NPCs' part sunk), and for minutes beside NPC shuttles. Both, and loot sold to one's own side (`Market`), earn merit (`Galaxy.merit`). No farming limit, on purpose:
  `documentation/combat_pay.md`.
- **`MarketMemory`** (owner 2026-12-23): what a side knows of a market, for NPC commanders: its own side's live,
  others' as its sensors last saw them. Not saved.
- **`Purse`** (`Galaxy.purse`): what each player's client is told about their own money and cargo, theirs alone.
  HUD: `BalanceLabel`, `TradeScreen` (`documentation/trading_screen.md`), `SupplyLabel` in `ui/hud/`.

Prices, recipe amounts, planet numbers, `SUPPLY_HOURS` and `minutes_per_budget` are placeholders.

## Open

- No cap on a member's waiting requests.
- Leaders (#102, `documentation/faction_leaders.md`): ask `Faction.led_by`, never `leader_id`. Spends waiting for
  approval and the audit have no screen, so a player leader can't approve any.
- `Faction.add_member` moves a character without `leave_faction` (no severance, service left behind).
