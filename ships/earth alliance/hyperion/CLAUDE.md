# ships/earth alliance/hyperion/

Loaded when working here. Project-wide rules: top-level `CLAUDE.md`; ships in general: `ships/CLAUDE.md`.

The EASS Hyperion, a capital ship (`hyperion.tscn`; hull in `hyperion_ship.tscn`).

- **Orientation**: forward is -Z, as for every ship. Its model faced +Z; the owner turned it (2026-11-29)
  by turning the root's children half a turn (hull `Hyperion`, `Guns`, `Engines`, `Area3DDock`,
  `Spawner`; camera moved), never the root (that turns the ship's own frame with it). The spawner faces
  launched fighters with the carrier's basis, not its own node's. `PatrolRoutes/Escort` (a ring) wasn't
  turned. Bays: `Spawner/Bay1..3` launch and dock, one ship each, with two `Approach*` markers apiece
  (`small_craft_bays`; the inherited `Area3DDock` has no shapes since deck control, 2026-11-30). `test_capital_thrust.gd` checks nose, main engines and launch facing.
- **Engines** (owner, 2026-11-29): 2 g at most with all thrusters together, and no reverse thrust: it
  brakes by flip and burn (autobreak turns the main axis into the motion and burns within 10 degrees,
  `HelmCapability.flip_and_burn`). Three main engines and four small thrusters keep the owner's 10:1
  `max_force` ratio; a thruster pushes `max_force` x its node's scale (20 and 5 here), so `max_force` is
  2.657e9 and 2.657e8 N. Values need tuning.
- **Rotation**: each thruster fires by its own torque (`Engines.request_thrust`). `Ship.thrust` measures
  lever arms with the `Engines` node's transform: without it (until 2026-11-29) its turned `Engines`
  mirrored every arm and it turned opposite the key (`test_capital_thrust.gd`). All seven push along one
  axis, so it can't roll and pitches one way only: more maneuvering thrusters are content to add.
- **Inertia** is set (`inertia`) from its 255 x 270 x 1017 m hull as a solid box of its 8.4e9 kg; Jolt's
  default was the mass itself, which would spin it at tens of rad/s². A main-engine yaw turns it about
  0.3 deg/s², a 180 degree flip in about 50 s.
- **Consoles**: Bridge (min rank 5), Helm (3, bound to `Engines`), ReadyRoom
  (`ship_systems/workstations/CLAUDE.md`). Tests: `test_capital_consoles.gd`, `test_capital_thrust.gd`.
- **Turrets**: 10 under `Guns` (`hyperionturret.gd`, `Turret`: a tick-driven gimbal, traverse and
  elevation angles at capped rates, 30 deg/s, elevation 0-60 deg; aims along the line from its guns, which
  sit 13 m up and 31 m out). Four `Gun`s each under `Body/Head/Guns` (10 damage, 1 s, 1000 m/s:
  placeholders) and a `camera` (the owner's export: its gunner's view). One console per turret,
  `Consoles/Turret1..10` (`console_turret.tscn`), in `Guns` order.
- **Hull**: 84 StaticBody3Ds below the ship (its own body has no shapes). They are made kinematic and moved with
  it each tick (`CarriedHull`, 2026-12-09): the server by its flight, a client by where it is drawn.
  Static, they stood still in the step and stopped a launching fighter beside B5 dead in Ran's frame.
