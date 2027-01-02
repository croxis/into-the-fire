# Scenarios

A scenario is the starting state of a world: its factions, the star systems to load, and the ships
and crew in them. A new game starts from one. Galaxy uses `scenario_id` (default `b5:sandbox`): a host
picks it under Game Type in the main menu (every scenario in the content, by title, `ScenarioLoader.choices`;
the last one hosted is remembered), a dedicated server with `--scenario`. The test server (`--testserver`)
starts Testbox unless given `--scenario` (owner, 2026-12-12: Testbox is the default for gameplay testing;
`LaunchOptions.TEST_SCENARIO`).

Development work that needs a world of its own gets a temporary custom scenario (owner, 2026-12-12): a
`.tres` registered under `[scenario]`, used while the work needs it and removed after, so the menu keeps to
the four below. A unit test can instead build a duplicated scenario in code, as `test_world_builder.gd` does.

Making the star systems themselves: `documentation/star_systems.md`.

Scenarios are data, not code. A different start (a Minbari campaign, a small test world, a mod's
setting) is a new scenario file, with no change to Galaxy.

## The pieces

| Piece | Where | What it is |
| --- | --- | --- |
| `Scenario` | `scenario/scenario.gd` | The resource: `starting_money` (credits in a player's wallet the first time they enter), `factions`, `systems`, `ships`, play-testing rules by system (`arena_systems`, `any_console_systems`), who claims each system (`claimed_systems`; `patrol_doctrine.md`), `respawn` (a `RespawnRules`, copied to `SpawnService.rules`; empty for the default), `players_pick_wing` (players pick a wing of their spawn ship's air group in the join picker, checked by the server, copied to `SpawnService.players_pick_wing`; off: the smallest wing, `documentation/factions.md`), `undercover_starts` (factions whose players may start under cover at others' stations, and the ship lent to them), `waves` (a `WaveRules`: enemy waves through a jump gate, sent by a `WaveDirector`, `waves/CLAUDE.md`; empty for none), and `arrivals` (ships that keep coming, below). |
| `ScenarioArrival` | `scenario/scenario_arrival.gd` | A ship that comes again and again (`ShipArrivals`): `name` (its countdown's name in saves), `ship` (a `ScenarioShip`, which may be one of `ships`; its position is not used and a number is added to its name), `every_seconds` of game time, `limit` (0, the default: none; else none comes while the faction has that many of the type), `beam_distance` (how far off a tachyon beam in hyperspace it appears, at a random spot clear of beacons and other ships). |
| `ScenarioFaction` | `scenario/scenario_faction.gd` | Name, parent name, player and children flags, `military` (its players are assigned a fighter, see only that and their own ships in the ready room below `any_craft_rank`, and are offered a random start; not passed on to its child factions), `any_craft_rank` (with `military`: the rank, by name in its ladder, from which they may also take any unassigned small craft of their side; empty: none may), `starting_rank` (by name in its ladder; empty: the lowest), `track` (its place among the starts on the join screen's Simple tab, from 1; 0: not there), `first_steps` (the checklist its new players get: `player_help.md`), `starts_at` (other sides' stations its players may also start and come back at), `starts_with_own` (its players start only aboard its own ships and stations, or those of factions below it, not elsewhere on its side), optional `FactionDoctrine`, rank ladder, `excluded_from_picture`, relations by faction name (none with a faction above or below it), its treasury's `starting_money`, `stipend` (credits it is given every hour of game time, the first as the world starts) and `stipend_from` (the faction that gives them, by name; empty: its parent), who may spend it (`spend_min_rank`, -1 for only its leader; `spend_allowance`, `spend_approval_over`). No wing flag: wings are carrier air groups (`ScenarioShip.wings`, `ScenarioCrew.wing`). `based_at` and `fleet` make it a trading company (`npc_cargo_runs.md`). |
| `ScenarioShip` | `scenario/scenario_ship.gd` | Content ID, node name, system, position (or `rails_body`: `star_systems.md`; with `near_body`, an offset from that body, starting with its velocity; `is_its_post` makes that its post, `ships_and_stations.md`), faction name, crew, `wings` (wings of its air group named with no pilots yet, for players: `documentation/factions.md`; ships only), `invulnerable` (shots do no damage, server side: `SpaceObject.invulnerable`), `loses_game` (hull 0 keeps it and ends the game: `WorldStatus`, `waves/CLAUDE.md`), and for a station with a `Market`: `market_targets` (the stock it wants of each good, which prices it), `market_stock`, `operating_funds`. Money and stock are given once: a continued world keeps its balances and what its holds had (a station whose hold no save has known yet opens with `market_stock`). `market_targets` are read from the scenario on every load. `production_recipes` (its `Production` modules' recipes), `economy_body` (the planet whose orbital trade station it is: `Scenario.bodies`, `economy/CLAUDE.md`), `hangar_stock` (ships its first hangar holds in a new world, content ID -> count; a continued world has what it saved, one saved before the hangar existed is stocked as new). |
| `ScenarioCrew` | `scenario/scenario_crew.gd` | Name, faction name (empty: the ship's), rank, `wing` (a wing of the ship's air group: `documentation/factions.md`, Carrier air groups; empty: none), console to sit at. |
| `ScenarioLoader` | `scenario/scenario_loader.gd` | Checks a scenario and builds the world from it. |
| `WorldIds` | `world_ids.gd` | Ship and pilot IDs for one world (`Galaxy.ids`). |

## The scenarios (owner, 2026-12-06)

| Scenario | ID | What it is |
| --- | --- | --- |
| Sandbox | `b5:sandbox` | The full game: every feature as it lands. Was the playtest. Sol has trade stations orbiting Europa, Ganymede and Callisto at their real distances (owner 2026-12-21), hours from the gate at sublight. A Raider carrier (24 Raider fighters, eight fighter pilots, two EA cargo shuttles; owner 2026-12-22) waits in hyperspace, 50 km from Proxima's beacon and 3.3 km off the beam to Sol (it moves with the trade: `raids.md`), and another like it comes every hour of game time, with no limit; players may join the Raiders (owner 2026-12-22, `ships/raiders/CLAUDE.md`). |
| PvP | `b5:pvp` | Ran only: Babylon 5 (invulnerable; a commander and deck control, so fighters launch) by Epsilon III, no hyperspace, so the gate refuses to open. Babylon 5's air group is Alpha, Beta, Delta and Zeta Wing, empty, with no NPC pilots (`ScenarioShip.wings`; no wing factions, owner 2026-12-16); players join Babylon 5 and pick a wing in the join picker (`players_pick_wing`). Ran is an arena: the wings fight each other (`Hostility.hostile_to`), Babylon 5 and its staff neutral to all of them, and they share Babylon 5's sensor picture. `content/scenarios/pvp.tres`, tests in `tests/unit/test_pvp_scenario.gd`. |
| PvE | `b5:pve` | Ran only: Babylon 5's air group (Alpha, Beta, Delta and Zeta Wing, two NPC pilots each aboard, all in Babylon 5's faction; no wing factions, owner 2026-12-15) defends Babylon 5 (can be hurt) against ever harder waves of Raiders arriving through the jump gate; lost when B5's hull reaches 0 (an end screen; the host restarts). Players join Babylon 5 and pick a wing in the join picker (`players_pick_wing`, below). Raiders: at war with the Earth Alliance (a score of -30, locked), closed to players, flying `b5:raider_fighter` (its own model, `ships/raiders/CLAUDE.md`) and the Raider carrier `b5:raider_carrier` (its own model, with an NPC gunner at each of its four turrets). Waves (`WaveRules` in the scenario, `waves/CLAUDE.md`): wave N is 2 + N Raider fighters (pilots in the Raiders' faction, the wave director's own: it orders them by name, so they need no air group; one more a wave, not two, since the carriers have gunners, owner 2026-12-22, not playtested yet), with a carrier on wave 3 and every third after; the gate opens a blue exit and they ride out of it; the next comes 60 s after the last Raider is gone or 5 minutes after the wave came. `content/scenarios/pve.tres`, tests in `tests/unit/test_pve_scenario.gd` and `test_wave_director.gd`. Raiders attack B5 (`order_attack`). Babylon 5 has `loses_game` (`ScenarioShip`): at hull 0 it is kept, and the game ends on every screen ("Babylon 5 lost, wave N reached"); a dedicated server restarts it 30 s later with its players still connected, a listen host chooses Restart or Menu. The HUD counts down to the next wave. |
| Testbox | `b5:testbox` | The scenario used most for testing; players may pick it too. Ran, hyperspace, Proxima (below) and Sol (`b5:sol_system`: the Sun, Jupiter, Io; Sol's gate orbits Io at 4,500 km, the EA trade station 50 km off it with its own staff and five fighter pilots; Europa, Ganymede and Callisto on rails, each with a trade station; all four stations are faction "Jovian Colonies" (Io merged in, owner 2026-12-22), which players may join and which patrols by Io's doctrine of 3 fighters; each moon station also has five Earthforce pilots ("<Moon> Patrol") and five Starfuries it keeps (three for the patrol, two to escort: owner 2026-12-23), parked 50-70 km from the gate (`*_station_at_gate` bodies; owner 2026-12-21: the Sandbox has them orbiting their real moons, hours away at sublight); planet supply and demand in `Scenario.bodies`, see `economy/CLAUDE.md`). Babylon 5 (invulnerable; a commander and deck control, so fighters launch) and its gate 50 km off it. Babylon 5's air group is Alpha, Beta, Delta and Zeta Wing, empty, for players (`ScenarioShip.wings`; no wing factions, owner 2026-12-16), and two wings of NPCs: "B5 Cargo Flight", and "B5 Reserve" (owner 2026-12-31), fourteen fighter pilots for its patrols and for wing leaders to summon (`wing_leaders.md`); players join Babylon 5 and pick a wing in the join picker (`players_pick_wing`). Any console in Ran and Sol. A ship jumps Ran -> hyperspace -> Sol and back: each is at its star's place in hyperspace (105 km apart, and a nav beacon at each; Routes, below). A ship comes out of a gate facing the nearest beacon: from Ran that is Sol, from Sol it is Proxima (42 km), with Ran 107 degrees to the side. `content/scenarios/testbox.tres`, tests in `tests/unit/test_testbox_scenario.gd`. |

**Proxima** (owner 2026-12-24; Sandbox and Testbox): Proxima Station and its gate by Proxima III (`star_systems.md`, Proxima), 130 million people.
Faction "Proxima Colony", under the Earth Alliance, which players may join: a commander, deck control, five fighter pilots (a patrol of 3) and
three shuttle pilots. It makes Machined Parts from Io's Common Ore
(`cargo_design.md`). Its people's
and its station crew's needs are `unmodelled`: at 130 million the population formula would buy any amount of anything, and nobody would run out of
trade. A world saved before Proxima was added has its zone but no station or gate there, so nobody can fly in: start a new world.

**Immolan** (owner 2027-01-01; Sandbox only): a Centauri trade station and gate over Immolan V (`star_systems.md`,
Immolan), 84 million people. Both are faction "Centauri", closed to players, who may still dock and trade. The
station has no crew, shuttles or production, and starts with its market full. A world saved before Immolan was
added has its zone but no station or gate there.

## Routes through hyperspace (owner, 2026-12-12 and 2026-12-13)

Each system's jump gate leads to its star's place in hyperspace (`System.hyperspace_point`, server only;
tests in `test_star_distances.gd` and `test_hyperspace_routes.gd`):

- **Distances**: the star's place in the star catalogue (`System.star_name`, Sol at the origin) times
  `Scenario.hyperspace_m_per_ly`, 30,000 by default: Ran and Sol, 10.5 light years apart, are 315 km apart
  there, about 3.5 minutes for a Starfury at the speed limit. An NPC on a TRAVEL order took 6.6 minutes
  from near Ran's gate to Sol, 5 of them in hyperspace: it speeds up, cruises at 0.9 of the limit and
  brakes early (`ai/CLAUDE.md`). Change it in a scenario to make every trip longer or shorter: Testbox has 10,000 (105 km, a little over
  a minute; owner, 2026-12-22). 0: no
  places, so no way out of hyperspace.
- **By hand**: `Scenario.hyperspace_points` (system content ID -> metres) puts a system somewhere else.
- The catalogue loads on a worker thread; the world builder waits for it (`StarCatalogs.require`) before it
  places beacons, headless or not.
- **Speed limit**: 1.5 km/s in hyperspace only (`System.speed_limit`, owner 2026-12-14; was 2), until fuel or heat limits ships. A
  ship comes out of the blue exit at 200 m/s at most (`JumpEntrance.arriving_speed`, owner 2026-12-28: slower), which is
  what NPCs go in at. Leaving hyperspace, a ship comes out at
  1 km/s at most (`JumpEntrance.leaving_speed`, owner 2026-12-13), so it can stop short of what its gate points at.
- **Going in**: a gate's blue pair in hyperspace opens at its system's point, as far from it as the gate's
  mouth is from the gate (`JumpDrive.hyperspace_frame`), facing the nearest other beacon. With no point, at the gate's own coordinates.
- **Coming out**: a ship in hyperspace within 10 km of a system's nav beacon (below; `BeaconRoute.arrival_range`,
  a component of the beacon, owner 2026-12-12; 10 km since 2026-12-31, 15 before), having been further out since it arrived (or one inside that
  asks, server-side: `BeaconRoute.ask_for_exit`, an NPC travelling there), opens that
  system's gate on its own (`JumpGateControl.arrival`; auto-open, no request; for any ship, hostile
  ones too, as for a jump asked of a gate, owner 2026-12-13; the gate's recharge applies). No beacon, no way out. The gate opens a blue exit at
  its mouth and a yellow entry at the point in hyperspace, its mouth facing the ship (a wide, level oval,
  as an upright gate's)
  (`JumpDrive.open_from_hyperspace`), and stays open while that ship is within 10 km. Through the entry,
  the ship rides out of the gate's blue exit in its system (`JumpEntrance.enter`).
- A ship just out at a gate's point doesn't reopen that gate until it has gone 10 km away and come back.
  One that waits near the point while the gate is busy (open for something else, or its last vortex still
  collapsing) or recharging has it open as soon as it can. Meanwhile its players hear why by comms, on the
  HUD line a refused request uses (`CommsReplyLabel`), e.g. "Sol gate can't open yet: recharging, ready
  in 1:15" (`JumpGateControl.tell_waiting`, every ship arriving, not only the nearest). It is told when it
  arrives, when the reason changes, and again every 5 s while it waits (`WAIT_NOTICE_SECONDS`, the HUD
  line's lifetime, so the line stays up and its clock, rounded up to 5 s, never shows less than is left);
  not every tick. Server-sent to the players aboard only (`Ship.comms.tell`), so under fog of war no
  other client hears of it. Nothing is said to a ship the gate is open for. Tests: "Waiting at the
  beacon" in `test_hyperspace_routes.gd`.
- The entry faces the nearest such ship; others coming from another side must go round to its mouth
  (its wall destroys, as any vortex's).
- No destination choice: you fly toward the point you want. A fast ship can reach the point while the
  vortex is still opening (2.7 s of flashes, then it grows).
- **Nav beacons** (owner 2026-12-12, the first piece of slice 2): each point has a beacon in hyperspace,
  named for its system ("Sol Beacon", `System.display_name`), placed as the world is built
  (`NavBeacons.place_all`, content `b5:nav_beacon`). Nothing to see or hit, nobody's (amber on the HUD).
  Any ship with sensors within its 30 km tachyon halo (`SpaceObject.tachyon_halo_m`) detects it, whatever
  hyperspace does to sensors, so fog of war shows it in `ContactBrackets` and it can be targeted like a
  station; out of the halo it is gone (hyperspace leaves no ghosts, `System.leaves_ghosts`, owner
  2026-12-12: nothing that drops out of detection there leaves a mark). Tests in `tests/unit/test_nav_beacons.gd`.
- **Tachyon beams** join each beacon to its 3 nearest (`TachyonBeams`, `System.beams`, server only), less any that
  leaves a beacon under 20 degrees from a shorter one (`MIN_ANGLE`, owner 2026-12-31). So Ran and Proxima have no
  beam between them (19 degrees from Sol at Ran), and routing by way of Sol is not built (croxis/itf#109). A
  beam's signal is 100% in its middle and falls off with the square of the distance from it: 90% at 300 m, 50%
  at 900 m, nothing past 3 km (a tachyon sensitivity of 1, `Sensor.tachyon_sensitive`, every ship's default);
  hyperspace doesn't dull it. Near its beacons a beam is received from further off (owner 2026-12-28): anywhere in the
  30 km halo, narrowing to 3 km at 50 km out (`TachyonBeams.NARROW_FROM_M`), so that a ship can lose the speed its gate
  gave it across its beam. With several received there, the arrow is for the beam whose far beacon the ship faces,
  unless it is within 3 km of one. A ship with any signal detects the beacons at both the beam's ends: coming out
  of Ran's gate onto the beam, Sol's beacon shows 315 km away (105 in Testbox). A ship
  anywhere in a beacon's halo also detects the beacons joined to it, on their beams or not (owner 2026-12-28): the exit
  from Sol's gate points down the beam to Proxima, off the one to Ran. Out of the halo and off the beam, they are gone
  from the HUD. The
  pilot's HUD shows the signal (`BeamCue`, owner 2026-12-13): a circle straight ahead, dull grey with none,
  dull white up to 50%, bright green from 90%, and below 90% a purple arrow toward the beam's middle. The Starfury's
  cockpit also shows the signal as a percent (owner 2026-12-14). In a halo it also shows a purple ring 1 km wide where
  each beam leaves it (`BeamRings`, owner 2026-12-28): on the beam, the far beacon is inside its ring. Not
  yet: content-chosen beams. Tests in `test_beam_signal.gd` and
  `tests/unit/test_tachyon_beams.gd`.
- **Flying in a halo** (owner 2026-12-28) is as in normal space: autobreak works, HUDs show velocity, no current. Out of
  it all three change back; the pilot's autobreak setting waits. Testbox's beacons are so close that halos cover the
  shortest route.
- **Lost** (`LostInHyperspace`, `Ship.lost`, owner 2026-12-28): a ship whose own sensors find no beacon and no other
  ship, of any side, is destroyed after 60 s (`System.lost_after_seconds`) with its cargo, no container left; its crew
  respawn as for any lost ship. Finding either ends the countdown. The HUD shows it (`LostLabel`). NPCs too, but not the
  Raider carrier (`Ship.never_lost`), which crosses from beam to beam for up to half an hour. Raider fighters read a
  beam out to 6.7 km (`tachyon_sensitive` 5), so that a scout at its post, 6 km off, has its bearings. Tests in
  `test_lost_in_hyperspace.gd`.
- **Currents** (`HyperspaceCurrents`, `System.currents_rms`, owner 2026-12-13): hyperspace itself moves, usually
  at about 60 m/s, in patterns 60 to 120 km long that shift over 10 to 20 minutes, different in each world
  (`WorldState.world_seed`). Ships are carried along, so a Starfury following a beam has to correct every 10
  to 30 s or so. None in a beacon's halo (30 km), the full current from 40 km out (owner 2026-12-28). The speed limit is relative to
  the current. Tests in `tests/unit/test_hyperspace_currents.gd`.

A scenario that doesn't load hyperspace (`b5:hyperspace`) has gates that refuse to open ("no hyperspace to
jump to", `JumpGateControl.refusal_for`): a ship going in would be lost.

The Sandbox is `content/scenarios/sandbox.tres`, registered as `b5:sandbox` in
`content/babylon5.cfg` under `[scenario]`. Its systems are Ran (`b5:ran`, owner 2026-12-06), hyperspace and
Sol: Babylon 5 and its jump gate on rails, and the Sol gate round Io. The EASS Hyperion (Earthforce, owner
2026-12-22) waits 5 km from Io Station (`near_body` `io_station`, its post; its helmsman holds it there) to guard the Jovian moons, with Captain Ellis Pierce on
its bridge (`ScenarioCrew.captain`), the Hyperion Wing's three pilots for its Starfuries, and General William
Hague, Earthforce's leader (`ScenarioCrew.leader`; Earthforce's ladder adds General above Captain). It
doesn't patrol between the moons itself yet: no AI flies a capital ship on patrol. Ran allows any-console play-testing here
(`any_console_systems`; with `arena_systems` too, the server sets them on its systems, and the world snapshot
carries them to clients, whose HUD colours read `System.arena`); Ran itself stays plain. Ran and Sol have
their places and beacons in hyperspace from the star catalogue (`test_world_builder.gd`).

Its factions (owner, 2026-12-14): Earth Alliance > Earthforce (its military) > Babylon 5 (a military too, owner 2026-12-31: `wing_leaders.md`), and players may
join any of the three, the Jovian Colonies, Interplanetary Expeditions (a trading company at Io, whose players may start at Babylon 5 or Proxima too: `npc_cargo_runs.md`) or the Raiders; new players are shown Earthforce, the Raiders, Expeditions and Babylon 5 first (`track`); Babylon 5's players start there alone (`starts_with_own`; owner, 2026-12-31); Earthforce has a patrol doctrine (`patrol_doctrine.md`), for the Hyperion. The Jovian Colonies
(Io, Europa, Ganymede and Callisto's stations) are as in the Testbox. Babylon 5 carries the show's cast (owner, 2026-12-31): Commander Jeffrey Sinclair, Susan Ivanova, Michael Garibaldi,
Dr. Stephen Franklin and David Corwin at deck control, and, as passengers in their own governments' factions, the
ambassadors Delenn, Londo Mollari and G'Kar. Ambassador is to be a special rank, with mechanics not yet
defined; until then they are shown by name only. Kosh comes when Vorlon space does, and Captain John
Sheridan with the Omega capital ships. There are no wing factions: Babylon 5's air group has Alpha, Beta, Delta and Zeta
Wing (owner, 2026-12-15), nine NPC pilots in Babylon 5's faction (`ScenarioCrew.wing`;
`documentation/factions.md`, Carrier air groups), and three of them fly its commander's patrol of 3
(`test_sandbox_launches_babylon_5s_air_group_on_patrol`). Babylon 5 can be destroyed, and losing it doesn't end the
game. The Raiders are a faction with a carrier in hyperspace and a new one every hour (`arrivals`), at war with the Earth Alliance (a score of -30, locked,
`ScenarioFaction.relations`; `documentation/factions.md`, Hostility and relations): they will prey on poorly
defended transports once the economy has some. No Narn for now. Dedicated servers play the Sandbox, so the
join smoke test and the lag scripts join Babylon 5.

## How things refer to each other

- **Factions by name.** A ship's `faction` and a faction's `parent` are names from the scenario's
  own faction list. Names are readable in the Inspector; the world gives each faction its numeric ID.
- **Systems and ships by content ID** (`b5:ran`, `b5:hyperion`), never by `res://` path,
  so a mod can replace a ship and existing scenarios use the new one.
- **Consoles by path inside the ship** (`Consoles/StationCommand`), the one node path a scenario holds.

## Editing a scenario

Open the `.tres` in the Inspector. Arrays of factions, ships and crew are edited in place: add an
element, choose "New ScenarioShip" (or Faction, Crew) and fill in its fields. Save, then run the tests.
`test_playtest_scenario_is_valid` fails if a name or content ID doesn't resolve.

To add a scenario, save a new `Scenario` resource and add it to a manifest:

```ini
[scenario]
narn_border="uid://<the uid of your .tres>"
```

## What happens at startup

On the server, `Galaxy.start_new_world()` hands the scenario to a `WorldBuilder`
(`world/world_builder.gd`), the one path a world starts by (a save will feed it too):

1. **Validate.** `ScenarioLoader.validate()` lists every problem: unknown or duplicate factions,
   unknown content IDs, content of the wrong kind (a system must be `system`, a ship entry `ship`
   or `object`, such as a jump gate), crew on anything but a ship, ships in systems the scenario
   doesn't load. If there are any, the game logs
   them and does not start. A typo gives a clear error, not half a world.
2. **Factions.** `build_factions()` makes a new `FactionRegistry`. Parents may be listed after their
   children. Doctrines are copied, so play never changes the scenario resource.
3. **Systems.** Every system and ship scene loads first, through `Galaxy.scene_loader`: the loading
   screen, one a frame, in the game; at once (`WorldBuilder.load_now`) in unit tests. The
   systems are then added in order. A system that fails to load is logged and its ships skipped.
4. **Ships and crew.** `populate()` places each ship (stations with `add_station`), gives it an ID
   from `Galaxy.ids`, sets its faction, spawns its crew through `Ship.spawn_crew` so clients receive
   them, and seats crew at their consoles. Then `Galaxy.world_built`; a host's own player may then
   pick a spawn point (`ready_to_spawn`).

Clients don't read scenarios. They receive factions on connect and ships and crew through the
multiplayer spawners, like any other world state.

## Why the loader is split in three

Each step can be tested without the others. `tests/unit/test_scenario.gd` checks validation and
faction building with plain resources, and `populate()` with a stand-in system node, so no Galaxy or
system scene is needed.

## Relation to saves

A scenario describes the same records a save will hold (see the design doc, *Saves*). A save is the
scenario's records plus everything that changed since. The world's data records live in one
`WorldState` (`world/world_state.gd`, `Galaxy.state`: factions, IDs, game name, player logins), apart
from scene nodes, so a save can serialize it and a test can build it without nodes; systems, ships
and crew are still nodes. Saving isn't built yet; when it is, it will
store records through a storage interface (SQLite on servers), and scenarios stay text so they can be
reviewed, merged and shipped by mods.

## Current limitations

- Players spawn aboard any ship of their side with launch bays (`SpawnService.spawn_points`); a scenario
  can't choose spawn points yet.
- Scenarios hold no player spawn rules, economy or orders yet.
- Ship and pilot IDs restart at 1 each new game, and player IDs each server run: nothing saves
  `WorldState` yet.
