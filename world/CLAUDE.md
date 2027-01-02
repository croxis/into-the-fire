# world/

Loaded when working in `world/`. Project-wide rules are in the top-level `CLAUDE.md`.

## Record layer (saves slice 2, #37)

A world's ships, stations and gates pass through plain records on their way to nodes, so a save loader
(#38) feeds the same path as a scenario: Scenario -> `ObjectRecord`s -> nodes.

- `records/object_record.gd` (`ObjectRecord`): ID (`ship_id`), content kind, content ID, name, system
  content ID, faction ID, flags; one inner class per component: `Motion`, `Hull` (hull and
  `system_points`), `Rails` (`OrbitRails`), `Drive` (`JumpDrive`), `Crew`. A null component means the
  scene's defaults, so an older record missing a newer component still builds (one table each later, #39).
  Records name content by content ID and other records by world ID, never paths or nodes.
- `ScenarioLoader.to_records`: no scene tree. Ship and pilot IDs come from Galaxy's `WorldIds` in scenario
  order; a `near_body` start becomes a position and velocity from that system's `Ephemeris`.
- `records/world_spawner.gd` (`WorldSpawner`): `spawn` / `spawn_all` build nodes (faction set once the node
  is in the world, so its faction owns it; crew through `Ship.spawn_crew`, seated, in their carrier's air
  group). `record_of` (`SpaceObject.to_record`) and `capture(galaxy)` write back: only when asked, before
  a save, never per tick. The two directions sit together so they stay inverses (`test_world_records.gd`).
- Not in records: player characters (the player journal keeps them, `saves/CLAUDE.md`), the AI's blackboard, and
  objects with `kept_in_saves` false (a jump drive's vortex, nav beacons: remade from other state). A
  record's `wings` seed a scenario's empty wings; the world's `AirGroups` keeps them after that.
- `ScenarioLoader.populate` and `spawn_crew` stay as wrappers (tests, `WaveDirector`). `ZoneTransfer.move`
  still copies node to node; moving it onto records is a possible follow-up.
- Saving and loading world records, game time, autosave (#38) and objects (#39, `ObjectSave`):
  `saves/CLAUDE.md`. A docked small ship has no node (its crew are the carrier's); its record is in its carrier's hangar
  (`ShipStorage`), saved as a stowed record (#45).
- Ships that keep coming (#60): `ShipArrivals` (`Galaxy.arrivals`, made when `Scenario.arrivals` has any) decides when
  and where, `WorldBuilder.place_arrival` builds the ship from a `ScenarioShip` as at the start. Its countdown
  (`WorldState.arrivals`) is saved as game time left; a save without one starts a whole interval. What a scenario
  reapplies on every boot (`keep_in_stock`, market targets) finds an arrived ship by its scene and faction
  (`is_like`), as it has no place in `Scenario.ships`.
- `WorldHappenings` (`Galaxy.happenings`, #120): signals for ships destroyed, attacked, docked, launched and arrived, gates
  opened, objectives closed and scores changed (`FactionScores`, #122). Server only, IDs not nodes, each emitted once by the code where it happens: a new way to
  dock, launch or arrive must emit it too. Loading a world is no news (`test_world_happenings.gd`).
- No tick may be skipped on the server: stations on rails are placed by the tick, ships only by being stepped,
  so a skipped tick parts them (46 m at Babylon 5). `EmptyPause`, `FreezeGuard` (the machine froze) and
  `WorldBuilder` (a save's scenes loading) see to it; anything new that sets or jumps the clock must too.
