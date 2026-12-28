# ship_systems/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`. Consoles: `workstations/`;
weapons: `weapons/`; engines and ship motion: `flight/`. Docking and deck control (`docks/`), hangars and launches
(`hangars/`): `.claude/rules/docking-hangars.md`; `netcode/`: `.claude/rules/ship-netcode.md`. Dumped cargo (`cargo/`, #62): `documentation/dumped_cargo.md`.

## Jump drives and jump points (owner, 2026-12-03)

- `TimedEffect` (`timed_effect.gd`): a component that opens and closes on the server's clock; its effect is an
  AnimationPlayer with "open" and "close", shown from the start tick. Timing is its own `open_seconds` /
  `close_seconds`, never the animation's length: animations are stretched to fit, so a client's choice of
  vortex style can't change when ships may jump (owner, 2026-12-05). `JumpDrive` (`jump_drive/`, a gate's or
  capital's own look and sound) and `VortexTimeline` extend it.
- The vortex is its own object: `jump_point/jump_point.tscn` (`b5:jump_point`, in the system spawner's list), a
  `SpaceObject` that stays where it opened (or rides its gate's rails), `takes_fire` false. Origin = mouth centre; the cone runs along -Z
  (13.3 km, mouth 2310 x 3450 m radii: the gate's vortex fully open).
- On rails, `VortexLook` (shrinking ships in a vortex): `jump_point/CLAUDE.md`.
- Vortex styles (owner, 2026-12-05): each client's look (`graphics/vortex_style`, a `vortex_style` content ID,
  options menu), a `VortexStyle` scene in `jump_point/styles/` made by `VortexVisual` on drawing machines only.
  Cosmetic only: timing, forces, hazard, shrink and flash are shared. Its optional `ring` (`VortexRing`) shows
  at a gate's mouth while it flashes (`VortexForming`).
- Direction (owner, 2026-12-04; `JumpVortex`, in component_state): ENTRY is yellow, swirling inward
  (`jump_vortex_entry.tres`, `swirl_speed` < 0), into hyperspace; a gate opens one. EXIT is blue, where ships come
  out; nobody enters hyperspace through it (walls still destroy). A `JumpDrive` ENTRY opening also opens its
  blue pair in hyperspace (owner, 2026-12-05; at its system's point there, `documentation/scenarios.md`), and they close together.
- `VortexForce` (while fully open, ships in `VortexHazard.in_reach`): an entry pulls toward the cone's point at
  `pull_acceleration` (600 m/s²); an exit pushes back 1.5x inward thrust and inward momentum per tick, so ships
  can't enter or brake in it. Added in `Ship._fly` and replayed by prediction (`Ship.forces.vortex`, passed to
  `ShipPrediction.reconcile` as `outside_for`, every tick).
- `VortexTimeline`: open until its maker closes it (a gate never closes it on a ship in transit); collapses if
  the maker is destroyed (`bind_maker`); the server frees it once closed.
- `VortexHazard` (server, each tick, only while fully open): cone maths, ships as spheres of `visual_radius`.
  Touching the wall (rim, sides, back) or crossing it between ticks destroys; in only through the mouth;
  `occupants()`. Crossing an entry's mouth starts an `EntryRide` (slice 1c, owner 2026-12-05; found live
  by `Ship.rides.check_entry` and in replays, server and pilot alike): no control, 2 s, place kept in the
  narrowing cone (parallel in the tunnel), drift eased out over 0.5 s, nose along the axis. All players
  aboard get the server's (`_receive_entry_ride`); the pilot eases onto it. `CockpitFlash`: white from the
  client's transition until the new ship arrives (cap 2 s, fade 0.5 s).
  At `transition_depth` (9.5 km) `JumpEntrance.enter` moves the ship to hyperspace
  (`ZoneTransfer`, `zones/CLAUDE.md`) on a `VortexRide` out of the blue pair: transition depth to mouth,
  in its cone lane, facing out, 1.5 s, slowing to its speed at the yellow mouth; frozen and placed each tick
  (`Ship.rides.follow`; its velocity only in snapshots, `motion_velocity`: a frozen body's velocity is a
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
  in. Scenarios place it like a ship (`ScenarioShip.rotation_degrees`); the Sandbox has one 35 km from B5.
  On rails it rides its own Kepler body, with a 100 km reference frame (owner 2026-12-12): near it,
  "stopped" is the gate's velocity (`documentation/star_systems.md`, `test_gate_frames.gd`).
- Late arrivals: `TimedEffect` joins the open animation's sounds where they'd be by now, loop included.
  Animate a sound's `playing` with discrete keys: a continuous track sets it each frame, restarting it.
- Players ask by comms (target the gate, C, Request jump: `JumpGateControl.request_jump`, sender-checked: the
  asker must pilot a ship within 50 km; any side, hostile too, owner 2026-12-13). The gate opens itself, and closes once
  its open vortex has been empty 30 s (10 s after a ship used it, if no other could still make it, #93). It can open again only `JumpDrive.recharge_seconds` (120 s, owner
  2026-12-04) after it starts closing; the refusal says how long is left. A refusal is told to the players aboard
  (`Ship.comms.tell`), shown 5 s by `ui/hud/comms_reply_label.gd`.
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
  yet: `Ship.sensor` is a resource).
- On the HUD: the target's selected subsystem (Y, `TargetSelector`), and the pilot's own ship (#91): `DamagePanel`
  lists what is damaged, `DamageNotice` says what is newly hit or lost, both from the synced points alone.
  `ShipPart` names systems by where they sit and which way they push ("Top left main engine"): keep its left and
  right the pilot's.
