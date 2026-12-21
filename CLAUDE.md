# Into The Fire

A persistent, self-hosted 3D space combat and trading sandbox set in Babylon 5, built in Godot; long term a
general sci-fi spaceship engine with Babylon 5 as the default mod. Early development: many systems are partial
or stubbed.

Docs: `documentation/` (`netcode.md`, `testing.md`, `content_registry.md`, `ships_and_stations.md`, `factions.md`, `scenarios.md`,
`command_line.md`, `sqlite.md`).
Design doc (target architecture, decisions, open questions): https://claude.ai/artifact/SbiKWXHGRsfhgvoeBBGW7J
Folders with their own `CLAUDE.md` (loaded when you work there): `ships/` (flight, own-ship prediction,
snapshots), `characters/` (pilot input, jitter buffer, disconnect and rejoin), `network/` (interest
management, fog of war), `zones/` (Jolt job pool warning).

## Working agreements

- Ask before large refactors or deleting files. The owner is learning netcode and testing, so explain the
  reasoning behind non-obvious choices.
- GDScript first. GDExtensions or engine modules if GDScript is not sufficient or when profiling shows a need.
- Prefer editing scenes through the Godot editor (godot-ai MCP tools) over hand-editing `.tscn`/`.tres`.
  If you must hand-edit, keep `uid` and `unique_id` values intact. To understand a scene, start with
  `scene_get_hierarchy` / `node_get_properties` (editor running) or `rg -n` for the node you need; read a whole
  `.tscn` only when that isn't enough (meshes and materials make them long).
- The README says no vibe coding; keep changes reviewable and small.
- Search with `rg`, which honours `.ignore` (addons, `demo/`, `*.import`, `*.uid` and the action maps are
  skipped). To search an addon, name its path: `rg NetworkTime addons/netfox`.
- Use the `researcher` agent for code lookups before reading files.
- This file holds only what applies everywhere; it loads in every session. A feature's detail goes in the
  `CLAUDE.md` of the folder its code lives in (create one if needed), with at most a one-line pointer here.
  `tests/unit/test_claude_md_budget.gd` fails past 10 KB here or in a folder: move detail, don't raise it.

## Engine: custom Godot 4.7.2 build (required)

Stock Godot will not open this project correctly. The build has:

- `precision=double` (large world coordinates). Jolt is built with `JPH_DOUBLE_PRECISION`.
- LimboAI as an engine module (BT/HSM classes: `LimboHSM`, `BTPlayer`, `BTAction`, ...).
- Physics stepping patch, godot PR 76462 (`PhysicsServer3D.space_step` / `space_flush_queries`), for
  per-zone manual stepping (not netfox physics rollback).

Jolt physics, zero gravity and damping. Speed cap raised to 10 km/s, spin cap 1350°/s
(`physics/jolt_physics_3d/limits/*`). Zone spaces are inactive and stepped by `ZoneStepper`; a space created
outside a zone is still stepped by the engine. Decision: `docs/adr/0001-custom-engine.md`.

Engine changes live in the godot-custom repo (usually `../godot-custom`), not here; releases and the CI
image: `documentation/engine.md`.

## Running

Main scene `res://entry.tscn`; flags parsed by `boot/launch_options.gd`, dispatched in `entry.gd`, all
listed in `documentation/command_line.md`. Modes: none (client with menu), `--server` (dedicated),
`--testserver` (host and play), `--testplayer` (auto-join).

Default port 2258, max 12 peers (`network/network.gd`). Dedicated servers run `--headless` on GPU-less
machines; nothing on the server path may depend on rendering.

## Code map

- `entry.gd`: boot and run-mode dispatch, owns `network` and `Galaxy`. `boot/`: `LaunchOptions`.
- `content/`: `ContentRegistry` and the `Content` autoload. Game code asks for content by ID
  (`Content.instantiate(&"b5:aurora_starfury")`), never by `res://` path; IDs are in manifests such as
  `content/babylon5.cfg`.
- `network/network.gd`: ENet host/join and the custom auth handshake.
- `Galaxy.gd`: the root of one world. Its data is a `world/WorldState` record (`Galaxy.state`: factions,
  `ids`, `game_name`, player logins), what saves will keep; `start_new_world()` builds it from
  scenario `scenario_id` (default `b5:sandbox`) with `world/WorldBuilder`; `world/WorldReplicator`
  sends joining clients a world snapshot (factions). `world_ids.gd`: ship and pilot ID counters (never statics).
- `waves/`: `WaveDirector` (`Galaxy.waves`), PvE enemy waves through a gate (its `CLAUDE.md`).
- `spawning/`: `SpawnService` (`Galaxy.spawns`): first spawn, rejoin, respawn by `RespawnRules`.
- `scenario/`: `Scenario` resources and `ScenarioLoader`; scenarios are content (`content/scenarios/`).
- `systems/`: each star system is a zone: a `SubViewport` with its own `World3D`, holding `ships`, `bolts`
  and their spawners. `System.find_for(node)` finds a node's system; `SystemSky` its sun and bodies, `SpaceBackdrop` its nebulae. Hyperspace's look: its `CLAUDE.md`.
- `addons/kepler/` (ours): bodies on Keplerian rails, `Ephemeris` (positions by time, SOI, ship gravity);
  its `README.md`. Star systems design: the design doc.
- `zones/`: `Zones` (`Galaxy.zones`) knows a world's zones and who is in each; look systems up there, never by
  `Galaxy/Zones/<name>` path. `ZoneView` draws the viewed zone in the main window (zone SubViewports don't render).
  `ZoneStepper` (`Galaxy.zone_stepper`) steps each system's physics space itself; modes FULL and PAUSED.
  `ZoneTransfer` moves a ship and crew between zones (hyperspace); see `zones/CLAUDE.md`.
- `ui/hud/`: `HudLayer` (`Galaxy.hud`), the local player's HUD, client-side only, with `ContactBrackets`. 2D UI inside a ship is never
  drawn, so HUDs go here (passenger HUD, a console's `hud_scene`). "Console" is a spacecraft's crew
  interface; "station" means a space station.
- Flashing effects honour the player's Reduce Flashes (`ui/flash_settings.gd` `FlashSettings`; photosensitivity):
  a new flash reads it, and nothing may flash 3 times a second at full strength.
- Orientation: every ship and station has its nose on -Z, top +Y (Godot's `Vector3.FORWARD`; forward is
  `-basis.z`). Turn a model that faces elsewhere in its scene, never in code; `test_ship_orientation.gd`.
- `ships/`: `SpaceObject` (base; its node components keep the rules in `space_object_component.gd`), `Ship`, `Engines`, `FlightIntegrator`, prediction (see `ships/CLAUDE.md`).
- `ship_systems/workstations/`: `Console` plus capabilities (Helm, Weapons, Command), each with a behaviour
  tree run in the occupant's `BrainHSM`. Helm's part in prediction: `ships/CLAUDE.md`.
- `ship_systems/weapons/`: guns and shots (weapons netcode, see its `CLAUDE.md`).
- `characters/`: `Character` (crew, player or NPC), input, LimboAI state.
- `factions/`: `Faction`, `FactionRegistry` (one per world, `Galaxy.factions`; found via
  `Galaxy.find_for(node)` or an explicit `faction_registry` in tests). ID 0 is "no faction".
- `objectives/`: `ObjectiveBoard` (`Galaxy.state.objectives`), how orders reach NPCs and players (its `CLAUDE.md`).
  `ai/` (NPC AI, its `CLAUDE.md`), `demo/` (LimboAI demo, not game code).

Autoloads include netfox (`NetworkTime`, `NetworkRollback`, ...), `Log`, `LimboConsole`, `LocalGameManager`
(local player id), `Content`, and `_mcp_game_helper` (godot-ai).

## Netcode

- ENet, encrypted with DTLS (`ServerIdentity`, `KnownServers` pins certificates), with Godot's high-level multiplayer (RPCs, `MultiplayerSpawner`, `MultiplayerSynchronizer`). Server
  authoritative. netfox 1.35 is installed, rollback disabled; own-ship prediction is our own (`ships/CLAUDE.md`). Decision: `docs/adr/0002-server-netcode.md`.
  netfox carries two patches marked "ITF patch" (`characters/CLAUDE.md`): reapply on updates.
- The simulation runs on netfox ticks, 60 Hz inside the physics frame, in a fixed order: `before_tick`
  characters hand input to their console's helm, `on_tick` ships run their helms then fly
  (`Ship._rollback_tick`), `after_tick` `ZoneStepper` steps each zone. Nothing ticks until a game is hosted or
  joined. Tests run ticks by hand with `tests/unit/ticks.gd`.
- Spawners only track nodes they spawned; reparenting across spawn paths is not replicated. Spawn with
  `spawn_function` and data dictionaries: crew via
  `ship.spawn_crew(Character.pilot_data(..., galaxy.ids.next_pilot()))`, never `add_child`.
- Never trust IDs sent by clients: validate every `any_peer` RPC on the server, and get the sender from
  `multiplayer.get_remote_sender_id()`, not arguments (see `Ship.request_launch`). Logins are checked by
  `network.gd` `check_login` first and never logged (they hold passwords).
- Interest management (N5): the server tells each client only about the ships its side's sensors see (fog
  of war); a ship a client doesn't know does not exist there. Read `network/CLAUDE.md` before changing
  spawning, synchronizers, RPCs to ship nodes, sensors or `Galaxy.interest`.

## Tests and CI

Tests need the custom engine binary (`GODOT` below). Details and CI jobs: `documentation/testing.md`.

- Unit tests: GUT 9.7.1, `tests/unit/test_*.gd`. GUT fails a test on any engine error, script error or
  `push_error` during it. `tests/run.sh` prints one line on a pass, only the failing tests' output otherwise
  (`tests/run.sh NAME` = `-gselect=NAME`; other GUT options pass through).
  ```bash
  GODOT=$GODOT tests/run.sh
  ```
- Smoke (headless server boot) and join (server plus client) tests; remove a `tests/smoke/known_*issues.txt`
  line when its cause is fixed.
  ```bash
  GODOT=$GODOT tests/smoke/server_smoke.sh
  GODOT=$GODOT tests/smoke/join_smoke.sh
  ```
- Write a failing test first when fixing a bug. No game state in statics; tests make their own (e.g. a fresh
  `FactionRegistry` in `before_each`).
- `test_ship_flight.gd` run on its own fails on a known Jolt warning (`zones/CLAUDE.md`); the full suite passes.

## godot-ai MCP

The editor addon exposes scene, node, script, filesystem and run tools. `editor_state` confirms the
connection; `game_eval` and game screenshots need the project running.

## Agent skills

- Issue tracker: GitLab (`glab`), gitlab.com/croxis/itf. See `docs/agents/issue-tracker.md`.
- Domain docs: single-context (`GLOSSARY.md` + `docs/adr/`, created lazily). See `docs/agents/domain.md`.
