# zones/

Loaded when working in `zones/`. Project-wide rules are in the top-level `CLAUDE.md`.

## Known issue: Jolt job pool warning

"Jolt Physics job system exceeded the maximum number of jobs" appears once after a long stall (loading):
netfox then runs several ticks in one frame, and the stepping patch's `space_step` (used by `ZoneStepper`)
doesn't free Jolt's finished jobs (`JoltJobSystem::post_step`); only the engine's own step does. Jolt waits and
recovers, so it is left as is until a new symptom appears. Known symptom: `test_ship_flight.gd` and `test_rewind.gd`
run on their own fail on this warning (the full suite passes); the AI pilot's long test flights hit it in
the full suite, so they excuse exactly this warning (`Ticks.excuse_jolt_job_pool`; remove with the fix). The fix belongs in godot-custom's stepping patch (`patches/`): wrap the call in
`JoltPhysicsServer3D::space_step` with `job_system->pre_step()` / `job_system->post_step()`, as `step()` does.

Zone model decision: `docs/adr/0007-zones-per-physics-world.md`.

## The pieces

- `ZoneView` draws the viewed zone in the main window: zone SubViewports don't render.
- `ZoneStepper` (`Galaxy.zone_stepper`) steps each system's physics space itself, after each netfox tick; modes FULL
  and PAUSED.
- `ZoneTransfer` moves a ship and its crew between zones (below).

## Render warm-up

`RenderWarmup` (`render_warmup.gd`, added by `entry.gd` on machines that render) draws each ship scene from
its own passenger camera for 2 frames, in the main window, under a black "Loading" cover, once Content has
loaded them. Without it a client's first look at a station cost a ~670 ms frame (the renderer building
pipelines: 19 surface, 8 draw, 14 specialisation), which also started the launch input stall. It only works
with the final graphics settings: MSAA changes every pipeline, so `DisplayManager._ready` applies the
player's settings (`apply`) before it runs. Startup gains about 0.8 s (one ~1 s frame, covered).
A game can start mid warm-up (`--testserver`): it only gives back the world and camera still its own, and
`ZoneView` saves `RenderWarmup.own_world(window)`, never the warm-up's.

Draw distance: `ZoneView` draws at least `MIN_FAR` (100 km) whatever the zone camera says (ship cameras keep
Godot's 4 km default), so the jump gate 50 km from Babylon 5 is seen (owner, 2026-12-04).

## Zone transfer (hyperspace slice 1a)

`ZoneTransfer.move` (`zone_transfer.gd`, server) moves a ship and its crew to another zone. A reparent isn't
replicated, so the destination gets a new node of the same scene (same `ship_id`, faction, health, system
points, component state, priority target) and the old one `leave()`s: freed, no `destroyed` signal, so no
crew respawn. Crew come through the new ship's crew spawner from `serialize()`, at the same console; the
server's `InputChannel` object goes to the new character, so the queue and cushion carry on. Order matters:
spawn, `leave`, `fog.refresh()`, then `_enter_system` and `occupy` (their RPCs need the client to have the
nodes). `FogOfWar.objects_in` skips objects freed this frame (despawn, no ghost), and `ShipReconciler` sends
state only once the pilot's client confirmed the ship. Helm modes (autospin, autobreak) are copied; clients
get them from each helm's own synchronizer. Not carried yet: NPC blackboard objects, targets. Hyperspace is `systems/hyperspace/` (`Zones.HYPERSPACE`, `Zones.hyperspace()`); `JumpEntrance` moves
ships there after riding in (slice 1c) and out of the entry's blue pair (slice 1b), `ship_systems/CLAUDE.md`.
