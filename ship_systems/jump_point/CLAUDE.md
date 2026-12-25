# ship_systems/jump_point/

Loaded when working here. Jump drives and vortices in general: `ship_systems/CLAUDE.md`.

## A vortex on rails (owner, 2026-12-07)

A gate riding a body (beside Babylon 5, 2.26 km/s) carries its vortex along.
`JumpDrive._make_point` gives the point's `OrbitRails` the gate's body and an `offset` (the mouth's place
from the gate, plus the gate's own offset), sent in its state, so every machine places it from the tick.
Rides in and out (`EntryRide`, `VortexRide`) carry a `drift`, the vortex's velocity when they start
(`OrbitRails.velocity_of`; zero for a still vortex, hyperspace's): the path is worked out in the vortex's
frame and carried along at it, and a ride out ends at its exit speed relative to the vortex. A ship's
exit speed is its speed relative to a moving vortex as it crossed the mouth (`JumpEntrance.exit_speed`;
a still one: relative to `Ship.reference_velocity`, as before). The ride in follows the rails' curve too
(`drift_acceleration`): its end is only 1 m past the transition, and Proxima's gate curves 1.8 m in 2 s, so ships
were lost there (bug 2026-12-25, `test_gate_on_rails.gd`). The ride out takes it as straight: about a metre at
Proxima, centimetres at B5; nothing there depends on it.

## Looks

- `VortexLook` (drawing machines only): in an entry or exit, a ship's visible parts (GeometryInstance3D) shrink about its
  origin, (1 - depth / transition)^2, never its body, thrusters or shapes. The local player's own ship
  shrinks 1 - depth / length and their eye with it (`Ship.view_scale`, `ZoneView.eye_of`): inside, a tunnel.
  `JumpEntrance.enter` flashes (jump_flash material, white) on the host and on `watchers()` as the ship leaves.

`VortexHazard.frame_at(tick)` is where the vortex is at the start of a tick (from its rails), when ships
are where the last step left them: crossings, wall checks, `VortexForce`, rides' frames and the exit lane
use it (OrbitRails may already have placed the node for the tick's end, 37.6 m on). The approach cue
(`VortexCue`) predicts from the ship's velocity relative to the vortex. Known small error: a prediction
replay maps old ticks with today's PredictionClock offset (`tick_here`), a few metres while it eases.

## Jump gates

Jump gates are automated and never crewed: `docs/adr/0009-automated-jump-gates.md`.
