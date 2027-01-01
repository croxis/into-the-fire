# NPC cargo runs

How a space station's NPC pilots carry goods to and from other stations in the station's own shuttles. GitLab issue
#63, planned in 7 slices. Built: slice 1, one run within one star system; slice 2, commanders who choose the runs; and
slice 3, runs between star systems, through the gates and hyperspace.
The code is in `ai/` (`commander_cargo.gd`, `cargo_desk.gd`, `cargo_run.gd`, `tasks/cargo/`, `trees/cargo_run.tres`)
and `economy/market_memory.gd`, and everything runs on the server.

Not built yet:

- slice 4: a long-distance autopilot;
- slice 6: freighters, which dock as capital ships;
- slice 7: ferrying fighters (parked). Its escorts are built: `npc_escorts.md`.

Slice 5, running from threats, is built: see "Running from a threat".

## Who sends them

A station's commander, about every 10 seconds, sends one shuttle on the run that earns most an hour
(`CommanderCargo`). In the Testbox the first leave as soon as the game starts: watch the server's log for "sends".

- **Where**: every station of its own side, or a neutral's it has seen, in any system its shuttles can reach by the gates.
- **Profit** is the price difference between the two stations, home's own price included, over the time out and back:
  250 m/s to and from the gates, 90% of the speed limit in hyperspace, and 150 s for the gates and for speeding up and
  braking (`NpcTravel.seconds_between`). Under 500 credits nobody flies (`MIN_PROFIT`). Prices move while a shuttle flies, so each run carries a
  limit: it never sells for less than the goods are worth at home, nor buys for more.
- **How many**: no more out than the cargo ships the station keeps (`keep_in_stock`: 3). Counted from the orders, so it
  holds after a save. Shuttles away count as kept, so the extra ones stay for sale.
- **Goods on the way**, any of its side's, count as already gone and arrived, and what they will cost as already spent:
  two shuttles don't fill one shortage, nor count on the same money.
- **Only trips under 2 hours** (`MAX_TRIP`): in the Sandbox a moon would take weeks before slice 4. So there
  only Io and Babylon 5 trade with each other; Europa, Ganymede and Callisto send nobody.
- **A lost shuttle** is bought again by its home at hull price (`HangarUpkeep`), once its fund can pay. That includes one
  lost on the way back: home keeps a space for it again as soon as it launches there. One destroyed in the other
  station's hangar, with that station, is not replaced.
- **A pilot whose shuttle was taken** at the other station is home again at once, as a passenger nobody sees.

Owner's decisions, 2026-12-23:

| Question | Answer |
| --- | --- |
| Which pilots | Anyone free in the station's air group, patrol pilots too: the first order decides |
| How much of its fund | All of it: no reserve, not even for a new shuttle. Between systems, 20,000 credits, half of a seller's target and three quarters of a buyer's stay for players (2026-12-24, #73) |
| What it knows | Its own side's markets as they are now (allies' too, once there is diplomacy); a neutral's as its side's sensors last saw it, as in X4 (`MarketMemory`; not saved) |
| A player in command | Runs go on, with a switch at the Command console ("NPC cargo runs", `CargoDesk`) |

The switch lasts while that player commands: the next NPC commander starts runs again. A save from before slice 2 has no
shuttle pilots at Io and Babylon 5; Io's fighter pilots fly its cargo when no patrol wants them.

Babylon 5's shuttle pilots fly its patrols when no cargo pays. Players in the Testbox also see "B5 Cargo Flight" among the
wings to join.

### What a day does to the stations

Measured 2026-12-23 with slice 3: 24 hours of the markets with the game's own code, each flight replaced by its
duration.

| After 24 h | Testbox, no shuttles | Testbox, shuttles | Sandbox, no shuttles | Sandbox, shuttles |
| --- | --- | --- | --- | --- |
| Runs between the systems | 0 | 105 | 0 | 2 |
| Babylon 5's fund | 355,525 | 2,808 | 355,525 | 333,748 |
| Babylon 5's water | 110 | 22,666 | 110 | 1,777 |
| Io's fund | 55,618 | 92,055 | 55,618 | 103,187 |
| Io's water | 1,222 | 1,307 | 1,222 | 0 |

- **The Sandbox's route runs dry at once.** Io starts with 2,000 water and 200 luxury foods and makes neither, and Babylon
  5 has nothing Io wants. After the first two or three runs nobody flies between the systems again.
- **In the Testbox the route is Europa to Babylon 5**, not Io: Europa makes water, and there it is near the gate. Babylon
  5 sends a shuttle there every 10 to 35 minutes. It wants 125,000 water, so it never stops buying: its fund is
  nearly empty after 12 hours, and from then on the loads shrink to what it can pay (100 to 200 a run).

**Out of date since #73 (2026-12-24)**: Io deals in every good and is given money, and moon goods
reach it as timed freight. Trade now lasts both ways: [cargo_design.md](cargo_design.md).

The same with slice 2, runs within one system only:

| Fund after 24 h | No shuttles | With shuttles |
| --- | --- | --- |
| Io | 55,630 | 96,219 |
| Europa | 9 | 4 |
| Ganymede | 27 | 42 |
| Callisto | 32,188 | 1,572 |

38 runs in all, 15 of them in the first 4 hours. Trade slowed because the buyers were broke: a moon sold its goods to its
station for as long as the station could pay, so Europa and Ganymede were nearly always broke within
hours, shuttles or not, and seldom able to buy a lost shuttle again. Money piled up at Io. Measured before 2026-12-30:
since then colonies take no money and bring none (`cargo_design.md`, "Colonies").

## Trading companies

Interplanetary Expeditions (owner, 2026-12-25) lives by trade: a faction under the Earth Alliance that players may join, with 50,000 credits,
two cargo shuttles and two NPC pilots, based at Io's trade station in the Sandbox and the Testbox. Code: `ai/company_trade.gd`
(`CompanyTrade`, once a minute); the scenario's part is `ScenarioFaction.based_at` and `fleet`; tests: `test_company_trade.gd`.

Its pilots fly the same CARGO_RUN orders, with `company_id` in the parameters. What differs from a station's:

- **Money**: its treasury pays and is paid at every station, Io too. Pilots waiting at the same time share it, or the first to
  leave would take it all.
- **Where**: between any two stations it can reach, from wherever the shuttle is. A run ends where the hold is empty, and the
  next starts there. What nobody would buy is sold at its base for what it fetches, or first thing on the next run.
- **No room left for players** (owner: whatever pays best), so on Io, Proxima and Babylon 5 it competes with them.
- **A lost shuttle** is bought again at Io from its treasury, and a new pilot hired for it. Never more than two shuttles for 0.3.0 (owner).
- **Its players** start at Io, or in the Sandbox at Babylon 5 or Proxima (`starts_at`, #89; its NPCs and base stay at Io), in no wing of the station (so no patrols of its), may take its shuttles (nobody else may), and trade with their own money. The NPCs go on with what is left.
- Io doesn't send its pilots on patrols, count its runs as its own, sell its shuttles or send fighters with them.
- Worlds saved before it don't have it.
- **Measured** (Sandbox, two hours, 2026-12-25, against the version without it): 31 gate crossings by cargo shuttles instead of 26, and
  no more server load. It took over Io's ore run to Proxima, which the stations then stopped sending their own shuttles on. Trips by
  Proxima take 45 to 70 minutes.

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

Between the systems, from Io to Babylon 5 or the other way round:

```
npc_cargo Io "Babylon 5" water 300
```

Measured 2026-12-23, out and back, docking included: 25 to 28 minutes in the Testbox, and 32 to 33 in the
Sandbox, where hyperspace between them is three times as long. Shuttles that share a gate wait for its recharge.

## A run

A run is a CARGO_RUN objective assigned to one pilot. Its `step` says what the shuttle does at the next dock:

| Step | Where | What |
| --- | --- | --- |
| BUY | `from_id` | Loads the station's own goods at home, or buys elsewhere |
| SELL | `to_id` | Sells elsewhere, or unloads at home |
| HOME | the pilot's station | Puts anything unsold back in store; the order ends |

- **Aboard**, `ai/trees/work_cargo_run.tres` (in the crew's tree, `ai/roles/crew.tres`) does the step on the shuttle's record
  in the hangar, or ends the run. When there is nothing to do here it fails, and the pilot launches in that same
  shuttle. The first launch picks it: the station's own, stored, not private, with the most room.
- **In flight**, `ai/trees/cargo_run.tres`: straight out of the bay (`LeaveBay`), by the gates to the next station's system if
  it is in another (`CargoRunElsewhere`, then `ai/trees/travel.tres` as it is: `npc_travel.md`), to within 3 km of the way in to the next
  station's bay, and no further while its hangar is full (`FlyNearStation`), then the same docking tree as a DOCK order (`ai/trees/dock.tres`).
- **Money.** The home station's operating fund pays and is paid, not the pilot. Its own goods cost it nothing at home.
  A small ship pays no docking fee anywhere, so neither does a shuttle.
- **Saves.** The trade and the step change in one call, and all progress is in the order's parameters. So a save never
  has one without the other, and a run goes on after a restart. The save format did not change.

## Running from a threat

A shuttle in danger runs, then goes on with its run (#75; the owner decided all of this on 2026-12-25). The rules are in
`ai/cargo_alarm.gd` (`CargoAlarm`). Whether it runs is code, not a tree: both the flying and the docked pilot's tree ask it, and
what they then do is in those (`OutrunThreat`, the way to its shelter, `WaitUntilClear`).

| | In a star system | In hyperspace |
| --- | --- | --- |
| Runs when | An armed hostile is within 10 km | It is hit, with an armed hostile within 10 km |
| Where to | The nearest station or warship of its side, at up to 1,000 m/s instead of 250 | On past the gate at full speed, 45 degrees off its way, away from them |
| There | Docks and stays aboard; without room it waits beside it | Flies on, then turns back to the beam |

- **Goes on** a minute after a threat was last seen near, and after 10 minutes in any case, so nobody stops trade by
  staying near. Alarms less than 10 minutes apart share those 10 minutes: else a Raider waiting on the route would turn it
  back each time it set out.
- **Only what its side's sensors see** counts. A hacked transponder fools it until the cover is blown. Unarmed ships
  and stations are no threat.
  A trade station's own sensors are a fifth as sensitive as a shuttle's: aboard, it knows less of what waits outside, unless
  a patrol sees it.
- **Trusts its guards**: it doesn't run, or stops running, while a fighter of its escort, or a player's armed small craft of
  its side, is within 5 km (4 km to stop
  running, so one at the edge doesn't turn it round and round). A patrol that passes by is no guard.
- **Goods and money** stay as they are: only the place it docks at next changes (`CargoRun.destination`), not the run's
  step. If the shelter is the station it was bound for, it trades there first.
- **Only a shelter it fits**: a Hyperion's bays are too small for a cargo shuttle, so it goes on to a station.
- **Guards' pay**: docking at a shelter ends a trip for `combat_pay.md`, so the minutes until then are paid.
- **An escort** whose charge shelters at home isn't over: it waits outside.
- **Saves**: the order holds it all, so a shuttle goes on running, or waiting, after a restart.
- It doesn't run while it goes into a vortex, nor within 10 km of the beacon it is bound for: the gate opens for it.

**Why only once hit in hyperspace**: Raiders catch a shuttle there because it brakes for the beacon. In a test raid one that
stopped braking on sight, 5.8 km off, or at 2.5 km, kept all its cargo four times out of four; turning back up the beam cost
as much as flying on. Running once hit still costs 3 or 4 of 10 containers. To let it run on sight, first make Raiders able
to catch a ship that doesn't brake.

It never drops cargo on purpose to be let go (owner).

## When something goes wrong

| What | Then |
| --- | --- |
| Price past the order's limit, stock out, market full, fund short, hold part full | Trades what it can; with nothing loaded it goes home |
| The other station destroyed, hostile, or refuses it | Goes home; the goods go back in store |
| No room or no bay there for 10 minutes | Goes home. For home itself it waits on |
| Home destroyed | Docks at the other station; the goods stay in the shuttle |
| A gate lost, so no way to the other station | Goes home; the goods go back in store |
| No way home either | Docks at the run's other station if it can get there (`shelter` in the order). The shuttle and unsold goods stay there; the pilot is home at once, as a passenger |
| No way to either, as in hyperspace with both gates gone | The order ends; the shuttle stays where it is, its cargo aboard |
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
- `BayDocking` steadies near the approach point (one already closing on the centre line needn't stop), then flies that
  line in: at 25 m/s with strong side jets (a Starfury), else 15, as a shuttle and a Raider jammed at 25 (#94). It doesn't steer back onto the point
  itself: a craft that turns slowly or has weak side jets swung to and fro across it for good. Nor does it aim straight
  for the bay: a shuttle has 6 m above and below, and jammed on the edge (`test_dock_flight.gd`).
- The space a turning ring sweeps counts as solid when planning a way (`HullAvoidance`). The way to a waiting spot goes
  through the ring between its spokes; it looked clear, and the ring hit ships or carried them round with it.
- Measure nearness to a station's bay, not its middle: at Babylon 5 they are 3.9 km apart.
- Every craft needs jets that can roll it: `Engines` counts a jet for a turn only when 0.4 of its torque is about that
  axis. The cargo shuttle's were at 0.37, so one knocked into a roll as it left Io tumbled near the gate for good
  (`test_a_knocked_craft_stops_spinning_and_flies_on`).
- Two stations may be in different systems, each with its own space: compare systems before distances
  (`CargoRun.is_near`, `system_to_reach`).
- The travel tree's legs can fail and start again. The cargo tree wraps it in an always-succeed, or a failed leg would
  fall through to flying at the station's place, in another system's coordinates.

Tests: `test_cargo_alarm.gd`, `test_cargo_run.gd`, `test_commander_cargo.gd`, `test_cargo_run_systems.gd`, `test_cargo_run_save.gd`, and with real
flight `test_cargo_alarm_flight.gd`, `test_cargo_run_flight.gd`, `test_cargo_run_systems_flight.gd`.

## Still open

- A pilot stranded in space, with nowhere left to go, stays there.
