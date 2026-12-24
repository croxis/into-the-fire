# ships/

Loaded when working in `ships/`. Project-wide rules are in the top-level `CLAUDE.md`. Two topics are rules
files of their own, loaded when you open a file their `paths:` list; read them yourself before planning work
on these:

- `.claude/rules/ship-netcode.md`: own-ship prediction, corrections, snapshots of other ships.
- `.claude/rules/docking-hangars.md`: docking, deck control, launches, hangars, ship ownership and captains.

## Flight

Decision: `docs/adr/0008-flight-integrator.md`.

`Ship.gd` extends `SpaceObject` (`space_object.gd`: what every object has) and adds flight. `Engines.gd`
(per-thruster forces), `crew.gd`, `PID.gd`. Split out of `Ship.gd`:
`ship_sensors.gd` (emissions, size and detection maths for fog of war), `ship_interest.gd` (which clients a
ship exists on; both in `network/CLAUDE.md`), `ship_snapshots.gd` and `ship_reconciler.gd` (`ship-netcode.md`),
`ship_launch.gd` (server: a player launching from a carrier, `request_launch`). `FlightIntegrator`
(`flight_integrator.gd`) is ship motion without nodes: ships set `custom_integrator` and take their
velocities from it each tick (`Ship._fly`), using Jolt's mass and inertia; Jolt still moves them and handles
contacts. Stations keep Jolt's own integration. It clamps to Jolt's speed limits
(`physics/jolt_physics_3d/limits/*`), so replays match Jolt.

Thrust is `max_force` x the thruster node's scale (the Starfury is tuned so). No or little reverse thrust: flip and
burn (`HelmCapability.flip_and_burn`). Hyperion: `earth alliance/hyperion/CLAUDE.md`.
A ship that can be knocked needs jets for pitch, yaw and roll, or it tumbles for good: a jet counts for an axis only
with over 0.4 of its torque about it (`Engines`), so roll jets sit wide (the medium freighter's stern ones, 70 m out).
The Hyperion can't roll, but nothing can knock it. `test_roll_control.gd`.
A thruster with `steers` off never fires to turn the ship; `color` tints its plume (an instance
parameter of `sfx/Thruster.tres`). Raider fighter's balance: `raiders/CLAUDE.md`.

Ships have no CCD (owner, 2026-12-09; `docs/adr/0006-no-ship-ccd.md`): Jolt sweeps a CCD body against others where they are after the step,
so beside B5 (37.6 m a tick) a ship was swept into a hull moving with it. Hull bodies below a flying ship
move with it (`CarriedHull`); a railed one's, `OrbitRails`. Place ships with `place()`, not `global_transform`.

`Ship.thrust` uses the ship's basis for force directions and lever arms, so scale changes thrust: place
ships with position and rotation only (`orthonormalized()`; Babylon 5's launch-arm spawn points sit at scale
0.81). `FlightIntegrator.step` keeps any scale, as Jolt does.

## Health

`Ship.health` starts at the scene's `max_health` (set in `_ready`; a client's spawn carries the server's).
Only the server destroys a ship at zero, once (`destroy`); clients see it despawn. Systems have their own
health: `ship_systems/CLAUDE.md`.
