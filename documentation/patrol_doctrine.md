# Patrol doctrine

How many fighters a base keeps out on patrol depends on where it is (owner, 2026-12-30). A base is a station or a
capital ship with a commander. Every faction can have these settings; the Earth Alliance's are below.

## The Earth Alliance's

| Where the base is | Fighters on patrol |
| --- | --- |
| Its side's system, by a gate (Io, EASS Hyperion) | 1 |
| Its side's system, far from any gate (Europa, Ganymede, Callisto; Proxima Station, 300 km from its gate: owner) | 0 |
| Neutral space, by a gate (Babylon 5) | 2 |
| Neutral space, far from any gate | 0 (not decided by the owner: no such base yet) |
| Any of them, with hostiles remembered in the system | 3 (as before 2026-12-30) |

Capital ships have their own numbers, the same for now. PvE and PvP keep three everywhere (PvE's Raiders two): they are battles.

## What the words mean

- **By a gate**: a jump gate or nav beacon in the same zone within `FactionDoctrine.near_gate_distance`, 200 km.
- **Its side's system**: the scenario's `claimed_systems` gives it to a faction with the same top faction. All else is
  neutral, another side's systems too. The Sandbox and Testbox give Sol and Proxima to the Earth Alliance.
- **Hostiles remembered**: seen anywhere in the system in the last minute (`ThreatAssessment`), or within 400 km of
  its gate in the last 20 (`ThreatMemory`), so a lull in a raid doesn't send the patrol home. It is the whole system:
  Raiders at Io's gate have Europa launch too.

## For players

- **The ordinary patrol** is offered at every base whose faction sets patrols for its kind, even where the number is 0.
- **The hyperspace patrol** (Petty Officers and up: `MeritRules.hyperspace_patrol_rank`) is offered only by a gate. NPCs' (`hyperspace_patrol`) is too.

## Settings

`FactionDoctrine.station_patrols` and `capital_ship_patrols`, each a `PatrolDoctrine`; left empty, such bases fly and offer no
patrols (the Sandbox's Raiders). A child faction without a doctrine uses its parent's. `CommanderPatrol.wanted_fighters`
picks the number, and adds `fighters_per_threat`. None of it is saved: a scenario's doctrine and claims apply on every boot,
to old saves too. Patrols pay from the base's fund (`PatrolShifts`), so these numbers are most of what a station spends.
Tests: `test_patrol_doctrine.gd`.
