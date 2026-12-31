# Cargo between Io, Proxima and Babylon 5

## Ore and Machined Parts (owner, 2026-12-25)

Spoo is gone. In its place, for now:

- **Io's station makes Common Ore** out of nothing, 240 an hour (`b5:make_common_ore`), and starts with 900.
- **Proxima Station makes Machined Parts** from it: 20 ore to 10 parts, 120 an hour (`b5:make_machined_parts`), and
  starts with 1,000 parts, so shuttles have a load to fetch from the first minute.
- **Stations and capital ships use Machined Parts to repair ships** (`RepairParts`), out of their own hold: a hangar's owner for
  the ships stored in it, a station for a capital ship at its dock. A wrecked Starfury takes 10, a wrecked Hyperion 50. With none
  aboard, repairs wait. Repairs still cost credits as well. Arenas use neither.
- A station or carrier its scenario says nothing about wants 200 and starts with them; Io starts with 150.
  Babylon 5 wants 1,000 and starts with 100. The Raider carrier has 200 and
  gets more only when players sell it some (below).

Amounts and prices are placeholders. Babylon 5 makes nothing now, so a trader starting there has nothing worth taking out: the first
load is at Io. **Only repairs use parts up**, so once every station has its fill, sales fall to what battles damage, and Proxima's fund
is what pays for ore. No simulation was made of this.

## Colonies (owner, 2026-12-30)

A trade station stands for the planet or moon below it. Once an hour of game time what the colony makes over its own needs
appears in the station's stock, up to its target, and what it lacks goes from it: shuttles nobody sees. **No money changes
hands** (`PlanetMarket`, `BodyEconomy`). Until then a colony sold to and bought from its station every minute, which left
Europa and Ganymede too poor to buy the goods they needed.

- What didn't fit, or wasn't there, is not made up for later.
- Exports are all income for the station, and imports all cost. What a station sells its own colony earns it nothing.
- **Colonies are no longer a money source.** A station lives by traders, freight and grants. Only Io has a grant, so one that
  makes nothing runs dry: Babylon 5's patrol wages use up its first 100,000 credits in about a day of play. A top-up from the
  Earth Alliance was proposed and is not built.
- An hour's batch is a quarter of a colony's target (`BodyEconomy.stock_hours`), so prices step on the hour.

In 72 simulated hours of the Sandbox, with peacetime patrols and without players or NPC shuttles, Ganymede got 60% of the
water it needed (2% before), Europa 34% of its food (11%), and 44% of Europa's spare water was used (7%).

## The Raider carrier's market (#77; owner, 2026-12-25)

A Raider player docks at the carrier with a cargo ship (one of its hacked shuttles, say) and trades from the ready room, on
the same screen as at a station. Code: `economy/market.gd`; tests: `test_carrier_market.gd`.

- **Pays half**: a flat half of each good's normal price, whatever its stock, for every good there is (Machined Parts 75, Common
  Ore 25). That is never more than a station's lowest price, so buying at a station to sell here earns nothing. Keep it so when prices
  change; a test checks every good.
- **Sells at a small markup**, a tenth (a placeholder): Machined Parts 83. Worth taking to a station under cover. That
  includes its own repair parts, food and water.
- **One fund**: the 20,000 credits it starts with also pay for replacement fighters and repairs, with no reserve (owner). One good
  haul can empty it; then it buys nothing and replaces no fighters until somebody buys from it. The refusal says what it has left.
- **Every carrier trades**, the hourly ones too, each from its own fund. So at most 20,000 new credits an hour reach players
  this way, and only for cargo.
- **Its own side only**, by who a player really is: a Raider under cover may trade, a visitor may not, even at peace.
- It wants 1,000 of each good (a placeholder) and keeps what it isn't sold on. It uses parts, food and water itself. Shot below
  half its hull it drops cargo of every kind, as any cargo ship does (`dumped_cargo.md`).
- It deals in every good because its Sandbox entry says so (`ScenarioShip.other_goods_target`). PvE's carriers have no such entry,
  and with unlimited supplies want nothing, so they don't trade.

## The design of 2026-12-24

What follows is the design of 2026-12-24, with Spoo in it, kept for its reasons and its other rules, which stand.

Approved by the owner 2026-12-24 (#73) and built the same day. Goal: goods worth carrying both ways for as long as the
server runs, and a new trader who earns from the first run.

## The owner's decisions, 2026-12-24

- New traders run cargo between star systems, by the gates and hyperspace, in a borrowed shuttle.
- Babylon 5 sells Spoo. For now it makes it out of nothing. (Until 2026-12-25.)
- Moon goods travel as **timed deliveries nobody sees**.
- **Io's station buys and sells every good**, even ones it neither needs nor makes, so players can sell anything there. NPCs
  take it on to the other moons.
- **The Earth Alliance puts money in Io's fund every 4 hours**, from a treasury that starts at 1 trillion credits.
- About 5 runs to the price of a first shuttle is right.

## How it works

- **Spoo** (until 2026-12-25): 64 to 96 credits, 1 m³. Babylon 5 makes 120 an hour and starts with 1,000. Io's people eat 100 an hour. Out of
  water, Babylon 5 works at half speed like any station (`LifeSupport`).
- **Borrowing**: no deposit. Earth Alliance players at Babylon 5 or Io, Jovian Colonies players at Io
  (`tests/unit/test_starting_trader.gd`). No rank either, except in the Sandbox's militaries: Earthforce's and Babylon 5's
  players borrow from Ensign up (`wing_leaders.md`).
- **Every good** (`ScenarioShip.other_goods_target`): Io wants 1,000 of each good its own list leaves out, a mod's too.
- **Grants** (`StationGrants`): 20,000 credits each 4 hours of game time (owner). Io's fund opens with 100,000, or nobody
  could sell there until money came in.
- **Timed freight** (`TimedFreight`, Sandbox only): once an hour, up to 1,000 units and half of the seller's stock, 4 hours on
  the way, paid for as it leaves. A station that makes a good sells it to all who want it. Io sells on what is worth more to
  the buyer. Io keeps its last 20,000 credits for traders. In the Testbox the moons are by the gate and shuttles fly.
- **Room for players** (`CommanderCargo.leave_room`): on runs between systems NPCs fill a buyer to a quarter of its target, leave
  a seller half of its own, and leave 20,000 credits.
- **Targets**: Io's water 6,000, luxury foods 400. Europa's water is 3,000 in the Testbox (15,000 in the
  Sandbox), so it can spare some for Babylon 5.

A world saved before this gets the trillion once (`content/migrations/fund_earth_alliance.gd`).

## What the simulation gives

24 hours of the game's own markets, commanders, freight and grants, with a duration in place of each shuttle flight. One trader
starts with 1,000 credits (in the Testbox too, where players really get 10,000), takes 15 minutes one way, always picks the load that pays best, and trades for 4 hours.

| After 24 h | Sandbox before | Sandbox now | Testbox now |
| --- | --- | --- | --- |
| NPC runs, Babylon 5 to Io | 0 | 81 | 78 |
| NPC runs to Babylon 5 | 2 or 3 | 14 | 185 |
| Io's fund | 103,187 | 114,294 | 316,372 |
| Babylon 5's fund | 333,748 | 439,809 | 120,644 |
| Trader joining at hour 10 has 4,000, a shuttle's price | - | 75 min, 5 runs | 75 min, 5 runs |
| Trader joining a new world has it | - | 105 min, 7 runs | 105 min, 7 runs |

- A buyer is filled to a quarter, not half: with a half left at each end, both prices met in the middle and a trader
  earned almost nothing once Io had money.
- A trader who joined at hour 10 stops earning at about 20,000 credits, 3 hours later: alone, they have filled both
  markets. A freighter, more goods and more systems are the answer.
- In the Sandbox no NPC takes goods to Babylon 5 in the first 6 hours: Io's stock is under half its targets until
  freight fills it. Players can.
- Babylon 5 stays short of water: it uses over 500 an hour.
- Io's fund holds at 80,000 to 115,000 in the Sandbox. With grants of 100,000 it grew to 594,000, for the same trade.
- Nobody has flown this. Several traders share the same profit.

## Open

- Nothing makes rare ore or quantium-40 yet, so Io buys them but has none to sell.
- Nothing makes up for the credits Spoo brought in, and since 2026-12-30 colonies bring in none either: lasting money comes
  from grants and the Earth Alliance's other pay.
- Visible freighters on the moon routes need the long-haul travel of #66.
