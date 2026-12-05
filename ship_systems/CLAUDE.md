# ship_systems/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`. Consoles: `workstations/`;
weapons: `weapons/`.

## Jump drives and jump points (owner, 2026-12-03)

- `TimedEffect` (`timed_effect.gd`): a component that opens and closes on the server's clock; its effect is an
  AnimationPlayer with "open" and "close", shown from the start tick. Timing is its own `open_seconds` /
  `close_seconds`, never the animation's length: animations are stretched to fit, so a client's choice of
  vortex style can't change when ships may jump (owner, 2026-12-05). `JumpDrive` (`jump_drive/`, a gate's or
  capital's own look and sound) and `VortexTimeline` extend it.
- The vortex is its own object: `jump_point/jump_point.tscn` (`b5:jump_point`, in the system spawner's list), a
  `SpaceObject` that stays where it opened, `takes_fire` false. Origin = mouth centre; the cone runs along -Z
  (13.3 km, mouth 1325 x 1780 m radii: the gate's vortex fully open).
- Vortex styles (owner, 2026-12-05): each client's look (`graphics/vortex_style`, a `vortex_style` content ID,
  options menu), a `VortexStyle` scene in `jump_point/styles/` made by `VortexVisual` on drawing machines only.
  Cosmetic only: timing, forces, hazard, shrink and flash are shared. Its optional `ring` (`VortexRing`) shows
  at a gate's mouth while it flashes (`VortexForming`).
- Direction (owner, 2026-12-04; `JumpVortex`, in component_state): ENTRY is yellow, swirling inward
  (`jump_vortex_entry.tres`, `swirl_speed` < 0), into hyperspace; a gate opens one. EXIT is blue, where ships come
  out; nobody enters hyperspace through it (walls still destroy). A `JumpDrive` ENTRY opening also opens its
  blue pair in hyperspace (owner, 2026-12-05; same coordinates until star anchors), and they close together.
- `VortexForce` (while fully open, ships in `VortexHazard.in_reach`): an entry pulls toward the cone's point at
  `pull_acceleration` (600 m/s²); an exit pushes back 1.5x inward thrust and inward momentum per tick, so ships
  can't enter or brake in it. Added in `Ship._fly` and replayed by prediction (`Ship.vortex_force`, passed to
  `ShipPrediction.reconcile` as `outside_for`, every tick).
- `VortexLook` (drawing machines only): in an entry or exit, a ship's visible parts (GeometryInstance3D) shrink about its
  origin, (1 - depth / transition)^2, never its body, thrusters or shapes. The local player's own ship
  shrinks 1 - depth / length and their eye with it (`Ship.view_scale`, `ZoneView.eye_of`): inside, a tunnel.
  `JumpEntrance.enter` flashes (jump_flash material, white) on the host and on `watchers()` as the ship leaves.
- `VortexTimeline`: open until its maker closes it (a gate never closes it on a ship in transit); collapses if
  the maker is destroyed (`bind_maker`); the server frees it once closed.
- `VortexHazard` (server, each tick, only while fully open): cone maths, ships as spheres of `visual_radius`.
  Touching the wall (rim, sides, back) or crossing it between ticks destroys; in only through the mouth;
  `occupants()`. Crossing an entry's mouth starts an `EntryRide` (slice 1c, owner 2026-12-05;
  `Ship.check_entry` on server and pilot's client): no control, 2 s to the transition, keeping its place
  in the narrowing cone (ships never meet; parallel in the tunnel), drift eased out over 0.5 s, nose along
  the axis. The server's ride replaces the client's (`_receive_entry_ride`). `CockpitFlash` (HUD): white
  from the client's own transition until the new ship arrives (cap 2 s, fade 0.5 s).
  At `transition_depth` (9.5 km) `JumpEntrance.enter` moves the ship to hyperspace
  (`ZoneTransfer`, `zones/CLAUDE.md`) on a `VortexRide` out of the blue pair: transition depth to mouth,
  in its cone lane, facing out, 1.5 s, slowing to its speed at the yellow mouth; frozen and placed each tick
  (`Ship._follow_ride`; its velocity only in snapshots, `motion_velocity`: a frozen body's velocity is a
  conveyor belt in Jolt). `Ship.ride_data` is spawn data, so the pilot's client rides it too and
  `ShipReconciler.ride_overrides` keeps the server's frozen states off it; control returns at `end_tick` on
  both. No pair, or no hyperspace: arrives where it was, or is destroyed. While it collapses (closing, by its
  maker or the maker's death) every ship partway or fully in it is destroyed, also one flying in before it has
  closed, and one still riding out of a blue pair.
- Approach cue (owner, 2026-12-05): `VortexApproach.predict` (no rendering, for NPCs too) and `ui/hud/vortex_cue.gd`:
  safe-window ring, crossing mark, wall warning for the helm.
- `JumpDrive` makes the jump point at its `vortex_at` marker `vortex_delay` s into opening (on the server's
  clock), closes it with itself, and with `hold_open_while_occupied` refuses to close on a ship in it.
- The jump gate (`ships/jump_gates/four_pylon/jump_gate.tscn`, `b5:jump_gate`), fully automated and never crewed (owner), is a frozen `SpaceObject`:
  its `JumpDrive` plays the flashes and sound (`JumpPointAnimation`) and opens the vortex at `VortexMouth` 2.7 s
  in. Scenarios place it like a ship (`ScenarioShip.rotation_degrees`); playtest has one 35 km from B5.
- Late arrivals: `TimedEffect` joins the open animation's sounds where they'd be by now, loop included.
  Animate a sound's `playing` with discrete keys: a continuous track sets it each frame, restarting it.
- Players ask by comms (target the gate, C, Request jump: `JumpGateControl.request_jump`, sender-checked: the
  asker must pilot a ship within 50 km, not hostile to the gate's side). The gate opens itself, and closes once
  its open vortex has been empty 30 s. It can open again only `JumpDrive.recharge_seconds` (120 s, owner
  2026-12-04) after it starts closing; the refusal says how long is left. A refusal is told to the players aboard
  (`Ship.tell_players` → `_receive_comms_reply`), shown 5 s by `ui/hud/comms_reply_label.gd`.
- Debug: console (`) `jump_open [name]` / `jump_close [name]` / `jump_exit [name]` (a blue exit), host only (`jump_drive/jump_commands.gd`).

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
