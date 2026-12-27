# waves/

Loaded when working in `waves/`. Project-wide rules are in the top-level `CLAUDE.md`.

Enemy waves for PvE (owner, 2026-12-07; `documentation/scenarios.md`).

- `WaveRules` (resource, `Scenario.waves`; null = no waves): the enemy's faction (its ships and crew),
  the hulls, and the curve:
  wave N = `base_fighters + fighters_per_wave x N` fighters (2 + N), a carrier on wave 3 and every third after
  (`carrier_from_wave`, `carrier_every`) with `pilots_per_carrier` passengers to launch. Timing: first wave
  `first_wave_seconds` after the world starts; the next `break_seconds` (60) after the last enemy is gone or
  `max_wave_seconds` (300) after the wave came, whichever is first. Placeholders: the owner tunes them.
  PvE's `fighters_per_wave` is 1 (owner, 2026-12-22; it was 2). At 2, eight NPC defenders alone lost in waves 7 to 9
  against the old stand-in carrier, and in waves 4 to 6 (four games) against today's with its gunners: every Raider
  lost respawns aboard a living carrier, so one that lives longer feeds the attack. At 1 it is not playtested. Its ~1 s stalls beside B5 with a carrier about were HullProbe
  rebuilding the carrier's hull (d9fae8e); two later games reached wave 10 with none.
- `WaveDirector` (server; `Galaxy.waves`, a child of Galaxy made by `WorldBuilder` with a copy of the rules,
  holding its hulls' scenes so an arrival reads no files). Runs in `after_tick` (`server_tick`, called by
  hand in tests). When a wave is due it opens the gate's blue exit (`JumpDrive.open(tick, EXIT)`, no
  hyperspace needed; a gate recharging (2 min after it closes, 30 s idle after opening) or with a vortex up would refuse, so
  `next_wave_tick`, the HUD countdown, is never before it can open (`gate_wait`, every tick; frozen at 2:00 while a
  vortex is still up, then runs down); the break counts
  once from when the last enemy was first seen gone (`_cleared_tick`); `gate()` is a jump gate object,
  never a ship's own drive; a vortex that hasn't come 30 s after opening is tried again), and once it is fully open
  makes the ships in it on a `VortexRide` out, as arrivals from hyperspace do (`JumpEntrance.enter`).
  Each starts at the transition depth or, for a broad hull, as deep as clears the wall (`clear_depth`):
  touching the wall destroys. Ships are added, then sized (`visual_radius` needs the tree), then given the
  ride and placed, all before the fog refresh that shows them (their crew's spawn), so the ride goes with
  the spawn. Crew through `ScenarioLoader.spawn_crew`: a fighter's pilot at `Consoles/Cockpit`, a
  carrier's captain at `Consoles/Bridge` (its commander launches by the Raiders' doctrine), deck control,
  a gunner at each turret (`_crew_turrets`; owner, 2026-12-22), and passengers. `enemies()`: every ship under `rules.faction`, launched fighters included,
  counted every `COUNT_EVERY` ticks. Fighters ride out on a ring round the axis, `SPACING` apart and clear of
  any carrier. It clears `Galaxy.waves` when it leaves the tree (a restart makes a new one).
- Attack (sub-slice c, owner 2026-12-06): every `COUNT_EVERY` ticks `order_attack` assigns each of its own
  pilots aboard an enemy ship (fighters' and carriers' passengers, who then launch; `_pilots`, by pilot ID,
  kept from carrier to fighter: `is_own_pilot`; not the captain or deck officer) an INTERCEPT on
  `rules.target_name` (Babylon 5). Given outright, it needs no air group (`CrewOrders.given_to`; owner,
  2026-12-15: its anchor is the target, not the pilot's carrier, and lone fighters have no carrier) and
  is followed from the gate 50 km out (beyond the doctrine's `intercept_range`), re-aimed when
  the target moves `FOLLOW_DISTANCE`; dead pilots' orders are cancelled. Within the Raiders' `intercept_range`
  (20 km) `Engagement` takes over: the nearest hostile, defenders or B5. B5's doctrine (its air group's pilots are in its faction)
  engages as far out, 20 km (owner, 2026-12-13), so NPC defenders meet Raiders attacking the station. `GunAim.reach_of`: a fighter keeps
  `GunFight.STANDOFF` from a station's or capital's hull (its `visual_radius`), not its middle, and fires within
  FIRE_RANGE of it. Simulated: wave 1 reaches B5 in about 100 s and takes ~70 hull a second off its 20000.
- Game over (sub-slice d, owner 2026-12-07): `WorldStatus` (`Galaxy.status`, `world/world_status.gd`) on
  every machine. Each tick the director publishes `wave`/`next_wave_tick` to it (an RPC only on change), for
  the HUD's `WaveCountdownLabel`; it sends nothing once `status.over`. A scenario ship with `loses_game`
  (Babylon 5 in PvE) has `SpaceObject.survives_zero_hull`: at hull 0 it is kept at 0 and emits `hull_lost`,
  which calls `status.object_lost` -> `lose` -> `EndScreen` everywhere ("Babylon 5 lost", "Wave N reached").
  A dedicated server restarts `WorldStatus.RESTART_SECONDS` (30) later; a listen host gets Restart and Menu.
  `Galaxy.restart_world`: validates the scenario, then `end_world` (objects `leave()` first, systems
  `END_WORLD_FRAMES` later: freed together, clients logged a despawn error per node), keeps logins and
  Player nodes, rebuilds, and sends the old world's clients a snapshot and `_world_restarted` (their spawn
  picker shows again). Menu (owner 2026-12-08: a proper leave path): `network.leave()` (offline), then
  `Galaxy.leave_world()` (everything goes at once, logins and Player nodes too; `world_left`), main menu; a
  client whose server goes (`network.server_lost`) does the same. Hosting or joining again works in the same
  run. Playtests: the host's console command `game_over` (`world/world_commands.gd`) takes what `loses_game`
  to hull 0 at once. Tests: `test_game_over.gd`, `test_leave_game.gd`, `test_network_leave.gd`.
- Tests: `tests/unit/test_wave_director.gd`, `test_raider_attack.gd`.
