# Scenarios

A scenario is the starting state of a world: its factions, the star systems to load, and the ships
and crew in them. A new game starts from one. Galaxy uses `scenario_id` (default `b5:sandbox`): a host
picks it under Game Type in the main menu (every scenario in the content, by title, `ScenarioLoader.choices`;
the last one hosted is remembered), a dedicated server with `--scenario`.

Making the star systems themselves: `documentation/star_systems.md`.

Scenarios are data, not code. A different start (a Minbari campaign, a small test world, a mod's
setting) is a new scenario file, with no change to Galaxy.

## The pieces

| Piece | Where | What it is |
| --- | --- | --- |
| `Scenario` | `scenario/scenario.gd` | The resource: `factions`, `systems`, `ships`, play-testing rules by system (`arena_systems`, `any_console_systems`), and `respawn` (a `RespawnRules`, copied to `SpawnService.rules`; empty for the default), and `waves` (a `WaveRules`: enemy waves through a jump gate, sent by a `WaveDirector`, `waves/CLAUDE.md`; empty for none). |
| `ScenarioFaction` | `scenario/scenario_faction.gd` | Name, parent name, wing and player flags, optional `FactionDoctrine`. |
| `ScenarioShip` | `scenario/scenario_ship.gd` | Content ID, node name, system, position (or `rails_body`: `star_systems.md`; with `near_body`, an offset from that body, starting with its velocity), faction name, crew, `invulnerable` (shots do no damage, server side: `SpaceObject.invulnerable`), `loses_game` (hull 0 keeps it and ends the game: `WorldStatus`, `waves/CLAUDE.md`). |
| `ScenarioCrew` | `scenario/scenario_crew.gd` | Name, faction name (empty: the ship's), console to sit at. |
| `ScenarioLoader` | `scenario/scenario_loader.gd` | Checks a scenario and builds the world from it. |
| `WorldIds` | `world_ids.gd` | Ship and pilot IDs for one world (`Galaxy.ids`). |

## The scenarios (owner, 2026-12-06)

| Scenario | ID | What it is |
| --- | --- | --- |
| Sandbox | `b5:sandbox` | The full game: every feature as it lands. Was the playtest. |
| PvP | `b5:pvp` | Ran only: Babylon 5 (invulnerable; a commander and deck control, so fighters launch) by Epsilon III, the four wings hostile to each other (Ran is an arena), no hyperspace, so the gate refuses to open. `content/scenarios/pvp.tres`, tests in `tests/unit/test_pvp_scenario.gd`. |
| PvE | `b5:pve` | Ran only: the four wings (allies; Ran is not an arena, two NPC pilots each aboard B5) defend Babylon 5 (can be hurt) against ever harder waves of Raiders arriving through the jump gate; lost when B5's hull reaches 0 (an end screen; the host restarts). Raiders: hostile to the Earth Alliance by relations (-10), closed to players, flying `b5:raider_fighter` (its own model, `ships/raiders/CLAUDE.md`) and the stand-in carrier `b5:raider_carrier` (a Hyperion tinted by `HullTint`). Waves (`WaveRules` in the scenario, `waves/CLAUDE.md`): wave N is 2 + N Raider fighters (pilots of the Raider Wing), with a carrier on wave 3 and every third after; the gate opens a blue exit and they ride out of it; the next comes 60 s after the last Raider is gone or 5 minutes after the wave came. `content/scenarios/pve.tres`, tests in `tests/unit/test_pve_scenario.gd` and `test_wave_director.gd`. Raiders attack B5 (`order_attack`). Babylon 5 has `loses_game` (`ScenarioShip`): at hull 0 it is kept, and the game ends on every screen ("Babylon 5 lost, wave N reached"); a dedicated server restarts it 30 s later with its players still connected, a listen host chooses Restart or Menu. The HUD counts down to the next wave. |
| Testbox | planned | Ran, hyperspace and Sol (the Sun, Jupiter, Io; Sol's gate orbits Io), for testing gameplay. |
| Ran on rails (test) | `b5:ran_test` | Babylon 5 and its gate only, for star-systems work. |

A scenario that doesn't load hyperspace (`b5:hyperspace`) has gates that refuse to open ("no hyperspace to
jump to", `JumpGateControl.refusal_for`): a ship going in would be lost.

The Sandbox is `content/scenarios/sandbox.tres`, registered as `b5:sandbox` in
`content/babylon5.cfg` under `[scenario]`. It is set in Ran (`b5:ran`, owner 2026-12-06): Babylon 5 and its
jump gate on rails, the EASS Hyperion (Earth Alliance, whose wings players join) 5.8 km from B5 and a Narn
cruiser (a Hyperion hull standing in, faction Narn Regime, closed to players) 80 km out, both `near_body`
B5 so they coast along with it. The wings are allies here (owner, 2026-12-07; PvP is the arena). Ran
allows any-console play-testing here (`any_console_systems`; with `arena_systems` too, the server sets them on
its systems, and the world snapshot carries them to clients, whose HUD colours read `System.arena`); Ran
itself stays plain. The Narn cruiser is beyond every Earth Alliance sensor at the start (a Hyperion-sized hull is seen at 1 degree from about
59 km), so fog of war has something to hide.
`test_playtest_has_an_enemy_its_players_cannot_see_at_first` checks that. It is an enemy by relations: the
Narn Regime's standing toward the Earth Alliance is -10 (`ScenarioFaction.relations`, by faction name;
`documentation/factions.md`, Hostility and relations).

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
3. **Systems.** Every system and ship scene loads at once through `Galaxy.scene_loader`: the loading
   screen, on worker threads, in the game; at once (`WorldBuilder.load_now`) in unit tests. The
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
