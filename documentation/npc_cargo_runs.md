# NPC cargo runs

How a space station's NPC pilots carry goods to and from other stations in the station's own shuttles. GitLab issue
#63, planned in 7 slices. Built: slice 1, one run within one star system, and slice 2, commanders who choose the runs.
The code is in `ai/` (`commander_cargo.gd`, `cargo_desk.gd`, `cargo_run.gd`, `tasks/cargo/`, `trees/cargo_run.tres`)
and `economy/market_memory.gd`, and everything runs on the server.

Not built yet:

- slice 3: runs through hyperspace;
- slice 4: a long-distance autopilot;
- slice 5: running from threats;
- slice 6: freighters, which dock as capital ships;
- slice 7: escorts (`npc_escorts.md`; within one system so far).

## Who sends them

A station's commander, about every 10 seconds, sends one shuttle on the run that earns most an hour
(`CommanderCargo`). In the Testbox the first leave as soon as the game starts: watch the server's log for "sends".

- **Profit** is the price difference between the two stations, home's own price included, over the time out and back at
  250 m/s. Under 500 credits nobody flies (`MIN_PROFIT`). Prices move while a shuttle flies, so each run carries a
  limit: it never sells for less than the goods are worth at home, nor buys for more.
- **How many**: no more out than the cargo ships the station keeps (`keep_in_stock`: 3). Counted from the orders, so it
  holds after a save. Shuttles away count as kept, so the extra ones stay for sale.
- **Goods on the way**, any of its side's, count as already gone and arrived, and what they will cost as already spent:
  two shuttles don't fill one shortage, nor count on the same money.
- **Only trips under 2 hours** (`MAX_TRIP`): in the Sandbox a moon would take weeks before slice 4. So nobody flies
  cargo in the Sandbox yet, nor from Babylon 5, which has no other station in its system before slice 3.
- **A lost shuttle** is bought again by its home at hull price (`HangarUpkeep`), once its fund can pay. That includes one
  lost on the way back: home keeps a space for it again as soon as it launches there. One destroyed in the other
  station's hangar, with that station, is not replaced.
- **A pilot whose shuttle was taken** at the other station is home again at once, as a passenger nobody sees.

Owner's decisions, 2026-12-23:

| Question | Answer |
| --- | --- |
| Which pilots | Anyone free in the station's air group, patrol pilots too: the first order decides |
| How much of its fund | All of it: no reserve, not even for a new shuttle |
| What it knows | Its own side's markets as they are now (allies' too, once there is diplomacy); a neutral's as its side's sensors last saw it, as in X4 (`MarketMemory`; not saved) |
| A player in command | Runs go on, with a switch at the Command console ("NPC cargo runs", `CargoDesk`) |

The switch lasts while that player commands: the next NPC commander starts runs again. A save from before slice 2 has no
shuttle pilots at Io and Babylon 5; Io's fighter pilots fly its cargo when no patrol wants them.

Babylon 5's shuttle pilots have no cargo to fly yet, so they fly its patrols. In the Testbox, where it had no NPC
pilots before, that puts three of its Starfuries out at the start. Players there also see "B5 Cargo Flight" among the
wings to join.

### What a day does to the stations

Measured 2026-12-23: 24 hours of the Testbox's markets with the game's own code, each flight replaced by its duration.

| Fund after 24 h | No shuttles | With shuttles |
| --- | --- | --- |
| Io | 55,630 | 96,219 |
| Europa | 9 | 4 |
| Ganymede | 27 | 42 |
| Callisto | 32,188 | 1,572 |

38 runs in all, 15 of them in the first 4 hours. Trade slows because the buyers are broke: a moon sells its goods to its
station for as long as the station can pay (`PlanetMarket`), so Europa and Ganymede are nearly always broke within
hours, shuttles or not, and seldom able to buy a lost shuttle again. Money piles up at Io.

## Trying one by hand

On the host's console (the ` key, with `--testserver`):

```
npc_cargo Ganymede Callisto foodstuffs 300
npc_cargo Europa Ganymede foodstuffs 200 fetch
```

The first sells 300 foodstuffs from Ganymede's station at Callisto's. The second sends Europa's shuttle to buy at
Ganymede and bring them home. A station's name may be shortened to its beginning, and `b5:` left off the good. The
command says why when it refuses. In the Testbox the stations are 80 to 120 km apart, so a run takes about a quarter
of an hour. The server's log has a line for each step.

## A run

A run is a CARGO_RUN objective assigned to one pilot. Its `step` says what the shuttle does at the next dock:

| Step | Where | What |
| --- | --- | --- |
| BUY | `from_id` | Loads the station's own goods at home, or buys elsewhere |
| SELL | `to_id` | Sells elsewhere, or unloads at home |
| HOME | the pilot's station | Puts anything unsold back in store; the order ends |

- **Aboard**, `WorkCargoRun` (`ai/roles/crew.tres`) does the step on the shuttle's record in the hangar, then the
  pilot launches in that same shuttle. The first launch picks it: the station's own, stored, not private, with the
  most room.
- **In flight**, `ai/trees/cargo_run.tres`: straight out of the bay (`LeaveBay`), to within 3 km of the way in to the next
  station's bay, and no further while its hangar is full (`FlyNearStation`), then the same docking tree as a DOCK order (`ai/trees/dock.tres`).
- **Money.** The home station's operating fund pays and is paid, not the pilot. Its own goods cost it nothing at home.
  A small ship pays no docking fee anywhere, so neither does a shuttle.
- **Saves.** The trade and the step change in one call, and all progress is in the order's parameters. So a save never
  has one without the other, and a run goes on after a restart. The save format did not change.

## When something goes wrong

| What | Then |
| --- | --- |
| Price past the order's limit, stock out, market full, fund short, hold part full | Trades what it can; with nothing loaded it goes home |
| The other station destroyed, hostile, or refuses it | Goes home; the goods go back in store |
| No room or no bay there for 10 minutes | Goes home. For home itself it waits on |
| Home destroyed | Docks at the other station; the goods stay in the shuttle |
| The shuttle destroyed | The order ends; its cargo is lost, or partly dumped (`dumped_cargo.md`) |
| Someone else took the shuttle | Before loading, the pilot takes another; after, the order ends |

An order ends COMPLETED if anything was delivered, else CANCELLED. `spent`, `earned` and `sold` in its parameters say
how it went.

## Traps

- A bay's node is where ships are put when they launch: keep it in its box, at the opening. The trade station's sat at
  the station's centre, so ships came out inside the hull (`test_trade_station.gd`).
- For a tick after docking the old character's tree still runs, on a ship queued for deletion. A task that changes an
  order must check that: a cargo run turned back there.
- Asking renews a clearance. `DockIn` does it once, at the start of the slow way in: a shuttle takes longer than one
  clearance to line up and go in.
- `AiPilot` stops near the approach point, then flies the bay's centre line in. It doesn't steer back onto the point
  itself: a craft that turns slowly or has weak side jets swung to and fro across it for good. Nor does it aim straight
  for the bay: a shuttle has 6 m above and below, and jammed on the edge (`test_dock_flight.gd`).
- The space a turning ring sweeps counts as solid when planning a way (`HullAvoidance`). The way to a waiting spot goes
  through the ring between its spokes; it looked clear, and the ring hit ships or carried them round with it.
- Measure nearness to a station's bay, not its middle: at Babylon 5 they are 3.9 km apart.

## For slice 3 (hyperspace)

- `CommanderCargo.best_run` looks only in the station's own system, and `CargoRun` finds its stations by one `system`
  parameter. Both need a system for each end.
- `trip_seconds` is a straight line at cruise speed. Through the gates it must count each leg, and `MAX_TRIP` decides
  what is too far.
- `MarketMemory` already knows an own-side market in any system.
- A pilot left in space when home and the other station are both gone still has nowhere to go.
