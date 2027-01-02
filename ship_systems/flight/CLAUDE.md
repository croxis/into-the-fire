# ship_systems/flight/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`; ships in general: `ships/CLAUDE.md`.
Decision: `docs/adr/0008-flight-integrator.md`.

`Engines.gd` (per-thruster forces), `PID.gd` (the helm's flight assist), `ShipReference` (what "stopped" means),
`CarriedHull`, `OutsideForces` (`Ship.forces`: vortices, gravity, medium; asked again by prediction replays).

`FlightIntegrator` (`flight_integrator.gd`) is ship motion without nodes: ships set `custom_integrator` and take their
velocities from it each tick (`Ship._fly`), using Jolt's mass and inertia; Jolt still moves them and handles
contacts. Stations keep Jolt's own integration. It clamps to Jolt's speed limits
(`physics/jolt_physics_3d/limits/*`), so replays match Jolt.

Thrust is `max_force` x the thruster node's scale (the Starfury is tuned so). No or little reverse thrust: flip and
burn (`HelmCapability.flip_and_burn`). Hyperion: `ships/earth alliance/hyperion/CLAUDE.md`.
A ship that can be knocked needs jets for pitch, yaw and roll, or it tumbles for good: a jet counts for an axis only
with over 0.4 of its torque about it (`Engines`), so roll jets sit wide (the medium freighter's stern ones, 70 m out).
The Hyperion can't roll, but nothing can knock it. `test_roll_control.gd`.
A thruster with `steers` off never fires to turn the ship; `color` tints its plume (an instance
parameter of `sfx/Thruster.tres`). Raider fighter's balance: `ships/raiders/CLAUDE.md`.

Gravimetric drives (`GravimetricDrive`, Centauri and Minbari; owner, 2026-12-31): a node under `Engines` beside any
thrusters; no visuals, pushes at the centre of mass, turns as a pure couple. Only `Engines.thrusters` are thrusters.
Where chemical engines push the same way, the drive is at full by `chemical_from` of the throttle and they light above
it (lower as it is damaged). The threshold is for pushing only: chemical jets that turn fire at any input.
The drive trims the turn of chemical engines with `steers` off (owner, 2026-12-31), up to its own torque
(`Engines.trimmed`); set `steers` off on a drive ship's main engines. Destroyed, it still gives `residual` (5%) of its push and turn (owner, 2026-12-31): no backup jets.
Each engine carries its own `drive` (`DriveProfile`: chemical on thrusters, gravimetric on `GravimetricDrive`), so a mixed ship gives off what each pushes with (`ShipSensors.thrust_by_drive`). Sentri: `test_sentri.gd`; Centauri military only, so no station stocks or sells it (owner, 2026-12-31). Planned, not built:
fins as damage targets, and inertial damping on the cockpit G readout.

Ships have no CCD (owner, 2026-12-09; `docs/adr/0006-no-ship-ccd.md`): Jolt sweeps a CCD body against others where they are after the step,
so beside B5 (37.6 m a tick) a ship was swept into a hull moving with it. Hull bodies below a flying ship
move with it (`CarriedHull`); a railed one's, `OrbitRails`. Place ships with `place()`, not `global_transform`.

`Ship.thrust` uses the ship's basis for force directions and lever arms, so scale changes thrust: place
ships with position and rotation only (`orthonormalized()`; Babylon 5's launch-arm spawn points sit at scale
0.81). `FlightIntegrator.step` keeps any scale, as Jolt does.
