# zones/

Loaded when working in `zones/`. Project-wide rules are in the top-level `CLAUDE.md`.

## Jolt job pool (fixed in 4.8-itf.1)

Burst ticks (netfox catching up after a stall) used to exhaust Jolt's job pool ("exceeded the maximum number
of jobs") because `space_step` never freed finished jobs. godot-custom's stepping patch now wraps
`JoltPhysicsServer3D::space_step` in `job_system->pre_step()` / `post_step()` as `step()` does, so the
warning, the test excuse (`Ticks.excuse_jolt_job_pool`) and the "fails when run alone" caveat are gone. If the
warning returns, a test fails on it again: don't excuse it, look at the patch.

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
