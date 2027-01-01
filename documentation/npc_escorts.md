# NPC escorts

How a station's fighters keep beside a ship until it is home. The owner decided the design on 2026-12-23 (GitLab
#67 has every decision). Steps 1 to 5 are built, through gates and hyperspace too. The code is in `ai/` (`escort_duty.gd`,
`tasks/escort/`, `trees/escort.tres`), and everything runs on the server.

Players who fly along are paid for it: `combat_pay.md`. Wings that players lead fly by the same tree: `wing_leaders.md`.

Not built: ferrying fighters to another station (#72), parked.

## Who sends them

A station's commander looks once a second (`CommanderEscort`, called by `CargoDesk`). Each of the station's own cargo
shuttles gets an escort when all of this holds:

- its side remembers a hostile in the station's system or the one the shuttle goes to (`ThreatMemory`: for 20 minutes
  after it was last seen, within 400 km of the system's gate), or, for a run between systems, a hostile small ship in
  hyperspace for as long (raids: `raids.md`);
- the shuttle is out flying in the station's system, not on its way home or in a vortex, and had no escort yet on this run;
- no wing led by an NPC goes with it instead (owner, 2027-01-01; `wing_leaders.md`, slice 8);
- a pilot and a fighter are free. Patrols and reinforcements come first, and fighters promised to pilots waiting to
  launch don't count. With none free the shuttle goes alone, unless one comes free while it is outward bound.

Doctrine's `escort_fighters` is the most that go with one shuttle: 2 for the Jovian Colonies and Babylon 5 in the Testbox
and the Sandbox, 0 unless set. In both scenarios a Jovian station has 5 fighter pilots and 5 Starfuries, so two are free
with its patrol of 3 out (owner, 2026-12-23); a world saved before that has 3 of each. In the
Sandbox only Io and Babylon 5 send shuttles, so only they send escorts.

A player commanding the station gets the same, once a minute, unless they stop its cargo runs.

## Asking for one

A player at the helm targets a station or capital ship of their side (T), opens comms (C) and picks Request escort
(`EscortRequest`, `Ship.comms.request_escort`). The answer is a line on the HUD.

- Free, and only for ships of its side (owner, 2026-12-23). No hostile need be remembered.
- As with shuttles: doctrine's `escort_fighters` at most, and patrols and reinforcements come first.
- Refused when the ship is more than 50 km away, in another system or docked, when nobody sits at the station's Command
  console, when no fighter is free, and when the ship has an escort already.
- A player who commands the station isn't asked: it is granted, and they are told.
- Send escort home, in the same menu, ends it. So does docking at the station they came from, staying docked anywhere
  else for 10 minutes, or flying that long with no player connected aboard (`IDLE_TICKS`), and being found hostile (a
  blown cover).
- A disguised ship gets the escort of the side it poses as, as with docking, until its cover is blown (owner,
  2026-12-23).
- One escort to a player: asking for another ship they fly sends the first home.

The ship's players are told whose escort they have (`Ship.comms.escort_from`) when they ask and each time it launches, so the
menu knows which to offer. One who boards later isn't: asking again tells them.

## Trying one

On the host's console (the ` key, with `--testserver`), once a shuttle is out flying:

```
npc_cargo Ganymede Callisto foodstuffs 300
npc_escort "Ravi"
```

Name the ship or its pilot, or the beginning of either, with or without the title ("Ens Ravi" works too). The fighters come from the station its pilot flies for;
another can be named after it (`npc_escort "Ravi" Europa`). The command takes pilots off patrol when no others are
free, because the Testbox stations' fighters are all on patrol.

## The order

An ESCORT objective: `charge_id` (the ship's ID), `anchor_ship_id` (the escorts' home), `system`, and `places` (its
pilots by place in the formation). `EscortDuty.post` picks the pilots and they claim it at once.

| When | The escorts |
| --- | --- |
| The charge flies | Keep their places beside it (`KeepFormation`) |
| It is docked, or within 3 km of a station's bay, its home's too | Hold off that station's bay (`WaitForCharge`); a player's wing comes sooner after a cobra bay launch (`wing_leaders.md`) |
| It shelters at their home from a threat (`npc_cargo_runs.md`) | Hold off that station's bay; the escort goes on |
| It docks at their home | They finish any fight, then dock too; the order is COMPLETED |
| Its player sends them home | They finish any fight, then dock; the order is COMPLETED |
| It goes into a vortex | Go in beside it (`FollowThroughVortex`) |
| It is in another system, or hyperspace, without them | Travel there on their own (`ChargeElsewhere`) |
| It is destroyed | They finish any fight, then go home; the order is CANCELLED |
| Their home is destroyed | The order is CANCELLED; they dock at the nearest carrier of their side, or travel to one in a system they can reach |
| One is shot down, or its hull is below the retreat line | It leaves the escort, and nobody takes its place |

## Fighting

- **Near the charge only** (`EscortDuty.guards`, `LEASH`): a hostile within their doctrine's range counts only if it is
  also within 5 km of the charge, or of the station the charge is docked at. One that goes further is let go, and they
  return to their places. With the charge in another system they fight nobody. An escort still catching up ignores hostiles that are not near the charge.
- **When the order is over**, a pilot with a hostile to fight stays on it, by the ordinary rule without the leash
  (`finish`). The order is marked `ended`: it doesn't start again if the charge sets out once more, and the charge can be
  given a new escort. The last pilot to leave closes it.

## The charge waits

A shuttle doesn't run from a threat while an escort is within 5 km (`npc_cargo_runs.md`); with none that near it does.

A cargo shuttle leaving home stops about 3 km out, clear of the station, until every escort is within 1 km of it
(`EscortDuty.charge_waits`, `WaitForEscorts` in the cargo tree). It waits a minute at most, once each launch, and not for
one that is fighting. More than 8 km out it doesn't stop: they catch up. Only NPC cargo shuttles wait.

Before a gate, and before the exit in hyperspace, any NPC charge waits for them again, a minute at most, before it asks
for the vortex (`GatherEscorts` in the travel tree).

## Through a vortex

Everyone goes through in formation (owner, 2026-12-23; #69).

- **When** (`EscortDuty.vortex_of`): an NPC's ship, as soon as its pilot goes for the mouth; a player's, when it is
  within 10 s of crossing it safely.
- **Lanes** (`AiPilot.thread_vortex` with a ship beside): each keeps to its own side of the charge, at its distance in the
  formation, and moves across with it. The side is picked once: the formation swings round as the charge slides onto the
  axis, and escorts that followed it changed sides in front of the charge.
- **Never ahead of it**: one that got through first would find the charge gone, and turn back.
- **In time**: a gate waits up to 30 s after the last ship in for an escort going in (10 s with nobody coming). Until the charge is in, only its own time counts, for it
  keeps the vortex open for its escorts.
- **Left behind**, they go alone by the ordinary travel tree, and catch up on the beam or in the next system. The gate
  takes about two minutes to recharge first. With no way there (their gate destroyed) they leave the escort and go home.
- **Over in another system** (the charge is destroyed, say): home through the gates, as patrols go (`HyperspacePatrol.send_home`).

A charge that goes there and back keeps the same escort. Measured there and back (`test_escort_systems_flight.gd`): each
vortex within 4 s of the shuttle, nobody closer than 114 m to another.

## The formation

`AiPilot.escort(leader, place)` (`EscortFlight`) only steers.

- **Places** (`Formation.offset`): one each side, slightly behind, 200 m plus both ships' own size.
- **Which way it faces** (`frame`): the way the leader flies, not its nose, which it turns about to brake.
  It swings round at 0.08 rad/s at most. It is kept on the leader, so all its escorts agree.
- **Swinging** (`spin`): the places move at up to 20 m/s as the leader turns, and escorts allow for it.
- **Apart** (`apart`): escorts steer clear of each other and the leader, 100 m between hulls. While they wait at a station
  too (`keep_clear_of`).
- **Getting there** (`way_past`): round the leader, never closer than 100 m between hulls.
- **Nose**: held the way the formation faces while side and reverse jets are enough, and the last kilometre is flown no
  faster than they can stop it from. It turns to use its main engines only for real catching up, or a leader that turns hard.

## Traps

- Docking and launching make a new node of the charge. Look it up by ID each time (`EscortDuty.charge_of`), and in the
  hangars (`docked_at`) before calling it lost.
- A place beside a ship at a station can be inside the station. That is why they wait outside from 3 km.
- A pilot who keeps the claim after being shot down would launch for it again: `SpawnService` calls `EscortDuty.lost`.

- A pilot whose faction has no doctrine, nor any above it, fights nobody and never retreats. Earthforce had none in the
  Testbox until 2026-12-23, so its patrols there never fired.

- An NPC pilot with orders never launches in a cargo ship (`ShipLaunch.choose_craft`): a Starfury that has flown docks
  behind the shuttles in the hangar's list. With no fighter left the pilot waits aboard.
- A pilot has "settled" at a gate only near its spot, not just slow: it asked for the vortex while turning back past the
  spot, too far off the axis, and the opening was wasted. Its own escorts don't take the middle spot from it either.

Tests: `test_commander_escort.gd`, `test_escort_request.gd`, `test_escort.gd`, `test_escort_flight.gd` and `test_escort_systems_flight.gd` (long flights),
`test_cargo_run_systems.gd` (between systems), `test_escort_save.gd`.
