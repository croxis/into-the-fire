# Raids on the hyperspace beam

Raider carriers waiting beside the tachyon beam send fighters at the cargo ships that pass, players' included (#74;
owner, 2026-12-24). They shoot until about half the cargo is out, then go home. A raid's NPC fighters don't collect, so
the cargo stays in space (`dumped_cargo.md`); the Raider fighter's own 5 m³ hold is for players.

The commander decides once a second in two trees, run one after the other by its command tree: `ai/trees/prowl.tres` (where
the carrier waits, and when it hides) and `ai/trees/send_raids.tres` (when to raid, and whom). Their tasks are in
`ai/tasks/prowl/` and `ai/tasks/send_raids/`; the rules they ask are in `ai/commander_prowl.gd` (`CommanderProwl`,
`test_prowl.gd`) and `ai/commander_raid.gd` (`CommanderRaid`, `test_raid.gd`). The tasks remember nothing
between two thoughts: progress is in the orders, the clocks and the faction (see Saves for what is kept). The two together:
`test_raid_commander.gd`. What a raid does once sent: `ai/raid_duty.gd` (`RaidDuty`) and the trees `ai/trees/raid.tres` and
`scout.tres`, for the objective types RAID and SCOUT. Tests: `test_raid_flight.gd` (a whole raid flown), `test_raid_way_home.gd`, `test_raid_save.gd`.

## Why it works the way it does

A cargo shuttle cruises at 1,350 m/s and nothing catches it (one that only passes a beacon slows less: `npc_travel.md`).
Only while it brakes for a beacon can a fighter, at 2 g (1.2 until 2026-12-31),
run up to its speed, and only one already waiting ahead of it. It must be done before the gate: from about 14 km in,
pilots keep off its vortex. So:

1. **Scout.** One fighter is always out, 240 km along the beam and 6 km beside it; on a shorter beam, 16 km short of the
   other beacon (within 10 its gate would open for it). Its tachyon sensor still reads the
   beam there, or it would be lost (`LostInHyperspace`). It sees a shuttle from about 12 km; ships on the beam see a fighter
   from 5.
2. **Launch.** When the scout, or any Raider, sees a hostile cargo ship coming that the raid can still get ahead of,
   three fighters launch, 7 s apart, and wait 50 km from the beacon. One waits 10 km further out as a lookout.
3. **Run.** They must start when it is some 25 km off, and a fighter sees a braking shuttle only from 13. So they
   work out where it should be from how the scout last saw it (`RaidDuty.expected`: it speeds up out of its gate, cruises,
   then brakes evenly, `course`; within 1.5 km of a measured flight), and turn and run toward the beacon. They start a
   little early, then burn only while they must to be nearly as fast as it when it draws level, and coast otherwise
   (`must_burn`). Beside it with nobody seeing it, they keep their speed (`keeps_pace`).
4. **Fight.** Whoever has a shot takes it, one of them a tick, and only while every shot already on its way could hit
   and still leave the ship a fifth of its hull. The first pilot keeps to the prey; the others turn on armed ships
   within 5 km.
5. **Home.** Each brakes, flies back, and asks to dock only when within 9 km of the carrier and slow. Its one
   bay is held by whoever is cleared.

They act only on what their side's sensors see (`FogOfWar`).

**Cargo ships that only pass the beacon** (#109). They can't know where one is bound, and mostly needn't: one that turns
by more than some 50 degrees there brakes like one that stops, to within 4 s until 25 km out (measured; at Sol, the
Sandbox's one corner, it is 73). On a straighter way it keeps its speed (1,054 m/s at 50 km for 25 degrees, against 768) and
no fighter catches it. So one going 1.2 times what a stopping one could is not chosen, and a raid already out on it
goes home (`RaidDuty.is_too_fast`); the next may go as soon as they are back, not after 30 minutes. One already hit may
be running: that raid goes on.

## Home from a star system

Raids are to follow their prey out of the gate (owner, 2026-12-31). They don't yet: they still attack on the beam. But the
way back works (2027-01-01, `test_raid_way_home.gd`), so that nobody will be stranded at Proxima once they do.

- **Whatever the state of the raid**, a Raider in a star system goes out by the gate, the raid over or still on, the pilot
  damaged or not: nothing holds it there until raids attack there. In hyperspace it then flies to its carrier as in step 5, or,
  not damaged and the raid still on, goes on with that until it ends. The order stays open until
  the last is near home, as ever. A jump makes a new character, so the tree goes by where the ship is and by the order.
- **A gate that isn't ready**, because it recharges or lets a ship out, they wait for 12 km to the side of it: cargo ships
  run from an armed ship within 10 km and see it about as far, and ships come out straight ahead of the gate. They set out
  again in time to be there when it is ready (`RaidDuty.keeps_away`), and for less than a minute's gain they don't
  leave. The gate tells anyone within 50 km how long it recharges; from further off they fly there first.
- **Trade goes first.** A ship waiting in hyperspace gets the gate the moment it is ready, and the Raiders wait another two minutes.
- **No gate left**, or their carrier gone and another of their side in that system: they leave the raid, and dock there if they
  can. Otherwise the next raid would wait for them for good.
- **A pilot with no orders at all** in a star system is called home by its carrier's commander (`CommanderRaid.call_strays_home`).
  It travels as other NPCs do, and so waits for a recharging gate right in front of it.
- They don't shoot back there yet.

Flown in tests: 1.5 to 2.5 minutes to get out from some 10 km off with the gate ready, then four to six to the carrier, 50 km
along the beam, one after another into its one bay. At the Sandbox's own Proxima gate, two minutes of recharge included: out after 2.5 minutes, aboard after 6 to 8.

## Out through the gate at a run

Built for raids that follow their prey out (2027-01-01); no raid uses it yet. From a hiding place 11 km out, just
beyond where a gate opens for an arriving ship, the ordinary way in (`npc_travel.md`) takes a fighter 38 to 56 s, as it slows to 200 m/s.
`AiPilot.charge_vortex` (`VortexCharge`) doesn't slow down.

- **All in the aim.** From 650 m/s a fighter needs some 11 km to stop, turned right about, and it has no side jets. So it burns all the way, and each time it
  steers it works out the quickest burn to its place in the mouth from how it moves now. That goes by its real thrust.
- **The wall still kills.** It charges only if the whole way is clear of it, its turn counted in, and if it will be through 3 s before the gate
  closes. Otherwise it goes in as everyone does, or waits outside. An exit in hyperspace says no time, but doesn't close on a fighter
  coming from beyond 10 km: inside that it counts as arriving, prey or none, and before that it is slow enough to stop.
- **A gate that closes ahead of it**, destroyed say: it flies on through where the vortex was and comes back. Within some 600 m
  of the mouth it is lost, as the collapse takes 0.9 s (at 200 m/s: 180 m).
- **It looks out for no other ship**, its prey included.

Flown in tests, from rest at 11 km, up to 80 degrees to the side of the mouth's axis: through 32 to 34 s after it set off, at 625 to 675 m/s,
380 m or more from the wall. Three fighters set off as the gate was open for a cargo shuttle 10 km out: they crossed at 33.4 s, the
shuttle at 34.7. So whoever sends them must let the prey go first. At 1.5 g: 37 to 39 s, at 550 to 590 m/s.

## Where the carrier waits

The owner's design, 2026-12-25: the carrier prowls the beams with scouts out, hides from a larger force, raids when its
commander sees a chance, and all of it is orders on the objective board. RAID and SCOUT are the pilots'; the helm has one
standing HOLD_STATION order, which a player there sees too and an NPC flies (`KeepOffBeacons`).

- **Raiding places**: 50 km from a beacon, two a beam (`CommanderRaid.routes`), but none on a beam under 66 km, and none
  where a hostile station, or a hostile armed capital ship they have seen, is within 200 km of the gate (`CommanderRaid.gate_is_guarded`;
  owner, 2026-12-31, for raids that follow the prey out of its gate). Stations are on everyone's charts. A warship counts only if Raiders'
  own sensors saw it there, for 20 minutes (`ThreatMemory`; owner, 2027-01-01: they know only what they can see, like everyone else). In the Sandbox that leaves Proxima and Immolan, whose stations are 300 and 250 km from their
  gates; further carriers wait where they came in. A carrier that learns of a guard at its gate calls its scout home and goes elsewhere, if it can. The carrier
  waits right beside, 3.3 km off the beam. Holding its place against the currents, its main engine shows from up to 37 km,
  at full burn from 48 (`SensorMedium.fades_from_m`; until 2026-12-28 90 and 151 km: seen from Sol's gate). It must: on the 127 km beam from Sol to Proxima a shuttle passes 75 s after the
  scout sees it.
- **Follows the trade**: 45 minutes with no cargo ship seen coming to that beacon, and it goes where its side last saw one,
  else to the place it left longest ago. Nobody launches meanwhile. Two carriers never pick the same place; with all taken, one stays where it is.
- **Goes by the beams** (owner, 2026-12-31), from beacon to beacon like every NPC (`npc_travel.md`), but further out: at 10%
  of the signal (`KeepOffBeacons.TRAVEL_SIGNAL`), 3.3 km off on its sensor, as where it waits. Ships on the beam see it from 3 km, and
  its own sensor loses the beam at 3.7. It goes round a beacon in its halo, 18 km from it, so no gate opens for it. It goes on its
  jets (`BeamSlide`), its nose along the beam: the currents swing harder than its reverse jets push, and so its side jets hold it by
  the beam. Six currents flown: 3.1 to 3.35 km off in five, 2.8 to 3.5 in the strongest. At its place it turns no more, so its
  bay holds still. From one side of Sol to the other: some 24 minutes, up to 125 m/s.
- **Hides** from an armed capital ship, or more armed small craft than it has fighters with pilots, seen within 50 km; from a
  capital anywhere along its own beam, as the scout sees it come. The
  scout and raid are called home, and it slides out to the far edge of the beam's signal (owner): 3.57 km off, where its own
  sensor, half again as sensitive to tachyons, still reads the beam and nobody else's does. It comes back when nothing strong
  has been seen for 10 minutes.

## Limits

- A side raids if its doctrine says so: `raid_fighters` (0: never; the Sandbox's Raiders 3) and `raid_every_seconds`
  (1,800), counted from one raid's start to the next's. A new world's first may start after `first_raid_seconds` (600; owner,
  2026-12-25: at 1,800 it fell in a gap between shuttles).
- One raid at a time for all the faction's carriers together, so the hourly carriers don't bring more raids. Whichever sees
  a chance first sends it; of several at one place, the lowest-numbered.
- No raid on a ship with a warship beside it, or more armed guards in sight than the raid has fighters.
- Four NPC pilots a carrier: three raid, one scouts.
- A scout shot down: no other goes for five minutes, and no raid for twelve.

## When it ends

| Why | How it closes |
|---|---|
| The prey is under a fifth of its hull: four tenths of its cargo is out (`CargoDump`) | Completed |
| All had to turn back while they could still stop before the gate (each does so alone) | Cancelled |
| The prey is gone: through the gate, or destroyed | Cancelled |
| Not seen for 4 minutes, or 10 minutes after launch even if seen | Cancelled |
| Two of the three lost, or gone home damaged (under a quarter of their hull) | Cancelled |
| The carrier is gone | Cancelled; they dock at another, in another system if need be |

The order stays open until the last one is near home, so the next raid waits for them.

## How raids went

First raid on real dedicated servers in the Sandbox, 2026-12-24, a shuttle with 10 containers of Spoo:

| | Servers | Containers lost | Hull left of 200 | Raiders lost |
|---|---|---|---|---|
| Alone | 6 | 3 or 4 | 24 to 48 | none |
| With its two Starfuries | 4 | none | 175 to 200 | 2 or 3 of 3; no Starfury was hit |

Again on 2026-12-25, once NPC shuttles ran when hit (`npc_cargo_runs.md`). A test copy, with the Proxima beam stretched to
315 km and the carrier beside it. One raid a server, on 100 units of ore:

| | Servers | Shuttle hit in | Units lost there | Hull left of 200 there |
|---|---|---|---|---|
| Alone, runs once hit | 4 | 1 | 30 | 56 |
| Alone, doesn't run | 3 | 2 | 0 and 40 | 107 and 36 |
| With its two Starfuries | 3 | none, but the fighters fought | - | - |

Too few to tell whether running saves cargo. Of the seven raids on lone shuttles four never hit theirs, whether it could
run or not: Raiders missing their prey is now the bigger limit.

Since the carrier prowls and the raid times its prey better (both 2026-12-25), on eight real dedicated servers, unmodified
Sandbox, one raid each in 69 minutes, all on a lone shuttle with 80 units of ore, about 65 minutes in:

| | Servers | Units lost | Hull left of 200 |
|---|---|---|---|
| Gave up its cargo | 5 | 32 | under 40 (that is what ends the raid) |
| Hit, but its gate got too near | 3 | none | not logged, over 40 |

- **A raid needs trade to come by.** Shuttles left Sol for Proxima at 4, 14, 29 and 66 minutes. A new world's first raid was
  due at 30 then (10 now), too late for the third, so it is the fourth that gets raided.
  The next left at 79, inside the 30 minutes between raids: one raid a server in 105 minutes, all 24 Raiders home after.
- **Why the carrier waits 45 minutes.** At 20, as first built, it left for the Sol end in that 37-minute gap, and eight
  servers had no raid in 72 minutes: from there it raids only what is bound for Sol.

## What the other side does

- Hostile small ships seen in hyperspace are remembered for 20 minutes, and stations then escort the shuttles they send
  between systems (`npc_escorts.md`). The parked carrier doesn't count, or every shuttle would always be escorted.
- NPC shuttles run once they are hit, unless they have a guard near: they stop braking and fly past the gate
  (`npc_cargo_runs.md`).
- No protection for new players (owner).

## Saves

The orders are saved like all objectives, the carrier's with where it is going and since when it hides or has seen no cargo.
Which other places had cargo is not saved. The clock is in `WorldState.arrivals` as "Raids: Raiders", so a reload brings no
raid sooner. In a world saved before 2026-12-25 the carrier starts at Sol's end of the beam to Ran, and finds the
trade by itself. Worlds saved before raids existed have no Raider pilots, so those carriers never raid; the
hourly ones that come later do.
