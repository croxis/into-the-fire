# ship_systems/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`. Consoles: `workstations/`;
weapons: `weapons/`. `JumpDrive` (`jump_drive/`): a component opening a jump point, a gate's or a capital ship's;
its effect is an AnimationPlayer with "open" and "close", shown from the server's start tick.

## System health (consoles slice 2, owner 2026-11-29)

- `SystemHealth` (`system_health.gd`) is a node under a system (its parent): `points` of `max_points`,
  `efficiency()` = points / max, linear, 0 = destroyed. It sets the system's own `health` if it has one
  (a thruster's force scales with it).
- Ships equip their thrusters (under `Engines`), guns (`Gun` under `Guns`, any depth) and launch bays
  (`Spawner`) with one each in `SpaceObject._ready` (`SystemHealth.equip`, a quarter of the hull's `max_health`),
  server and clients alike, in scene order; a scene may place its own to set other points. The list is
  cached (`SpaceObject.system_healths`).
- Damage (owner: hull plus nearest system): `ShotField` passes the hit position to `SpaceObject.take_shot`; the
  hull takes the damage and so does the system nearest the hit within its `hit_radius` (6 m, times the
  node's scale for big systems: the Hyperion's thrusters reach 120 m).
- Effects: thrusters push `efficiency` of their force; a gun's cooldown is divided by it and a destroyed gun
  doesn't fire; destroyed launch bays launch nothing (`Ship.find_free_spawner`). `Engines` and `Guns`
  define `is_operational` (any part working), so `ConsoleCapability.is_available` turns false.
- Sync: `SpaceObject.system_points` (every system's points, in order) is a spawn and on-change property of the
  ship's `MultiplayerSynchronizer`, so own-ship prediction pushes with the same thruster health. Not
  tick-stamped: until an update arrives (about a round trip) the pilot predicts with the old health, one
  small correction per hit, and a predicted shot from a gun the server just lost goes unconfirmed. A
  length mismatch between the lists logs a warning. Damaged thrusters count in `Engines.max_force_along`.
- Launch bays are hit near any bay (the `Spawner`'s children), not its origin.
- Not yet (owner): repair; hardpoints and upgrades; sensors, comms, power and life support (not nodes
  yet: `Ship.sensor` is a resource); a HUD for system damage (only the targeted subsystem so far:
  Y, `TargetSelector`).
