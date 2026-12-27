# zones/

Loaded when working in `zones/`. Project-wide rules are in the top-level `CLAUDE.md`.

## Jolt job pool (fixed in 4.8-itf.8)

"Jolt Physics job system exceeded the maximum number of jobs" had two causes, both fixed in godot-custom:
`space_step` never freed finished jobs (patch 0001), and on a loaded machine the worker threads fell behind when
many steps ran in a row, so finished jobs filled the pool (patch 0004: a step first waits for them). On an engine
older than itf.8 a test can still fail on this warning alone under load; it is harmless. Don't excuse it in tests.

Zone model decision: `docs/adr/0007-zones-per-physics-world.md`.

## The pieces

- `ZoneView` draws the viewed zone in the main window: zone SubViewports don't render.
- `ZoneStepper` (`Galaxy.zone_stepper`) steps each system's physics space itself, after each netfox tick; modes FULL
  and PAUSED. On a server, systems without a player take one step every `quiet_ticks` (4) ticks: next section.
- `ZoneTransfer` moves a ship and its crew between zones (below).

## Systems without a player run slower

One long step every 4 ticks (`ZoneStepper.quiet_ticks`, `--quiet-ticks=N`; tests: 1 unless `QUIET_TICKS` is set),
on the first tick of each four. Nobody is sent anything from there (`Galaxy.interest`), and pilots' prediction
never sees it: a system with a player, or the one the host looks at, runs every tick.

- Whatever moves or checks what moved in `on_tick` starts with `System.steps_at(self, tick)`: 0 means not now,
  else how many ticks to cover. On a ship that is `step_ticks`. Its state after the step is at `tick + step_ticks`,
  never `tick + 1`.
- "Every Mth tick" is `System.falls_due(tick, M, ticks)`, not `tick % M == 0`: a slowed system sees only every
  fourth tick. The same for anything counted or shared out by tick.
- Between steps everything there is up to 3 ticks ahead of `NetworkTime.tick` (`System.ticks_ahead`), 113 m beside
  Babylon 5. Save a place with `place_by_clock`.
- An NPC's flying gets less steady with longer steps, and a flaw that shows once in 30 flights showed once in 3
  (2026-12-26). Fly a change at both rates, from many starts: one run says little.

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
