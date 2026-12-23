# NPC escorts

How a station's fighters keep beside a ship until it is home. The owner decided the design on 2026-12-23 (GitLab
#67 has every decision). Steps 1, 2 and 4, within one star system, are built. The code is in `ai/` (`escort_duty.gd`,
`tasks/escort/`, `trees/escort.tres`), and everything runs on the server.

Not built yet:

- step 3 (#69): through a gate and hyperspace in formation;
- step 5 (#71): a player asks for an escort by comms;
- ferrying fighters to another station (#72), parked.

## Who sends them

A station's commander looks once a second (`CommanderEscort`, called by `CargoDesk`). Each of the station's own cargo
shuttles gets an escort when all of this holds:

- its side remembers a hostile in the system (`ThreatMemory`: for 20 minutes after it was last seen, within 100 km of the
  system's gate);
- the shuttle is out flying and not on its way home, and had no escort yet on this run;
- a pilot and a fighter are free. Patrols and reinforcements come first, and fighters promised to pilots waiting to
  launch don't count. With none free the shuttle goes alone, unless one comes free while it is outward bound.

Doctrine's `escort_fighters` is the most that go with one shuttle: 2 for the Jovian Colonies and Babylon 5 in the Testbox
and the Sandbox, 0 unless set. In both scenarios a Jovian station has 5 fighter pilots and 5 Starfuries, so two are free
with its patrol of 3 out (owner, 2026-12-23); a world saved before that has 3 of each. Nobody flies cargo in the
Sandbox before #63 slice 4, nor from Babylon 5 before slice 3, so only the Testbox's Jovian stations send escorts yet.

A player commanding the station gets the same, once a minute, unless they stop its cargo runs.

## Trying one

On the host's console (the ` key, with `--testserver`), once a shuttle is out flying:

```
npc_cargo Ganymede Callisto foodstuffs 300
npc_escort "Ens Ravi"
```

Name the ship or its pilot, or the beginning of either. The fighters come from the station its pilot flies for;
another can be named after it (`npc_escort "Ens Ravi" Europa`). The command takes pilots off patrol when no others are
free, because the Testbox stations' fighters are all on patrol.

## The order

An ESCORT objective: `charge_id` (the ship's ID), `anchor_ship_id` (the escorts' home), `system`, and `places` (its
pilots by place in the formation). `EscortDuty.post` picks the pilots and they claim it at once.

| When | The escorts |
| --- | --- |
| The charge flies | Keep their places beside it (`KeepFormation`) |
| It is docked, or within 3 km of a station's bay, its home's too | Hold off that station's bay (`WaitForCharge`) |
| It docks at their home | They finish any fight, then dock too; the order is COMPLETED |
| It is destroyed, or leaves the system | They finish any fight, then go home; the order is CANCELLED |
| Their home is destroyed | The order is CANCELLED; they dock at the nearest carrier of their side |
| One is shot down, or its hull is below the retreat line | It leaves the escort, and nobody takes its place |

## Fighting

- **Near the charge only** (`EscortDuty.guards`, `LEASH`): a hostile within their doctrine's range counts only if it is
  also within 5 km of the charge, or of the station the charge is docked at. One that goes further is let go, and they
  return to their places. An escort still catching up ignores hostiles that are not near the charge.
- **When the order is over**, a pilot with a hostile to fight stays on it, by the ordinary rule without the leash
  (`finish`). The order is marked `ended`: it doesn't start again if the charge sets out once more, and the charge can be
  given a new escort. The last pilot to leave closes it.

## The charge waits

A cargo shuttle leaving home stops about 3 km out, clear of the station, until every escort is within 1 km of it
(`EscortDuty.charge_waits`, `WaitForEscorts` in the cargo tree). It waits a minute at most, once each launch, and not for
one that is fighting. More than 8 km out it doesn't stop: they catch up. Only NPC cargo shuttles wait.

## The formation

`AiPilot.escort(leader, place)` only steers.

- **Places** (`formation_offset`): one each side, slightly behind, 200 m plus both ships' own size.
- **Which way it faces** (`formation_frame`): the way the leader flies, not its nose, which it turns about to brake.
  It swings round at 0.08 rad/s at most. It is kept on the leader, so all its escorts agree.
- **Getting there** (`way_past`): round the leader, never closer than 100 m between hulls.

## Traps

- Docking and launching make a new node of the charge. Look it up by ID each time (`EscortDuty.charge_of`), and in the
  hangars (`docked_at`) before calling it lost.
- A place beside a ship at a station can be inside the station. That is why they wait outside from 3 km.
- A pilot who keeps the claim after being shot down would launch for it again: `SpawnService` calls `EscortDuty.lost`.

- A pilot whose faction has no doctrine, nor any above it, fights nobody and never retreats. Earthforce had none in the
  Testbox until 2026-12-23, so its patrols there never fired.

- An NPC pilot with orders never launches in a cargo ship (`ShipLaunch.choose_craft`): a Starfury that has flown docks
  behind the shuttles in the hangar's list. With no fighter left the pilot waits aboard.

Tests: `test_commander_escort.gd`, `test_escort.gd`, `test_escort_flight.gd` (long flights), `test_escort_save.gd`.
