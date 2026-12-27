# ship_systems/weapons/

Loaded when working in `ship_systems/weapons/`. Project-wide rules are in the top-level `CLAUDE.md`. The
owner's design choices: favour the shooter, fire events (not networked bolt nodes), Starfury player fire first.

## Firing (weapons netcode W1)

- The trigger rides in the pilot's tick-stamped input (`fire_primary`, bit 3 of `InputChannel`'s flag byte).
  `Character._apply_input` hands it to the console's `WeaponsCapability.trigger(pressed, tick)`, which fires
  its system (a `Guns` node: `Guns.fire_at`, each `Gun.fire_at`). Not in replays: guns fire once per real tick.
- Cooldowns count ticks (`Gun.cooldown_ticks`), so server and shooter agree on when a gun fires.
- Nothing aboard fires while a vortex has the ship (`Ship.rides.is_on`: in an entry or out of an exit; owner 2026-12-05).
- The Starfury cockpit's Weapons points at `../../../Guns`. The owner decides gun tuning (values under Shots).

## Shots (W2)

- A shot is data (`Shot`: origin, velocity, fire tick, damage, shooter), a straight line by tick number, not a
  physics body. `Gun.make_shot`: from the muzzle along the gun's +z (the scenes' convention: the Starfury's `Guns` node is
  turned half a turn, so +z is the ship's forward) at the gun's speed plus the ship's velocity.
- Each system's `ShotField` (`System.shots`) is stepped after that system's physics step (`ZoneStepper` calls
  `System.after_step`), so hulls are where this tick put them: at tick N+1 after tick N's step (a shot fired
  at N leaves from the pose before it), so the stretch to N+1 is tested and the history kept as N+1. On the server each shot's stretch of path this
  tick is tested against each nearby ship but its shooter, alone and in that ship's own frame (`_hull_hit`,
  `HullProbe`: a private physics space at the origin holding the ship's body and the bodies under it; Jolt's
  single-precision broadphase missed hulls 1.58e11 m out), and a hit calls `Ship.take_shot`. Clients never
  decide hits. Shots last 600 ticks. A battle has hundreds in the air: what `_hull_hit` does per shot must stay cheap
  (ships are listed once a step, far ones skipped first), and `test_shot_field_cost.gd` checks no hit is lost by it.
- Bolts dissipate: a gun's `bolt_radius` and `growth` go on each shot (`Gun.shot_from`, also used for fire
  events, which carry only the path). Size is 1 + growth x seconds in flight; the radius grows with it and
  damage is divided by it. The hit test sweeps a sphere of that radius (`HullProbe._sweep`: `cast_motion_into`,
  then `get_rest_info_into`; radius 0 is a ray), rewound shots too, and `Bolt` is drawn at that size.
  Starfury: 765 m/s, 0.25 s cooldown, damage 10, radius 0.5 m, growth 0.5/s (1.5 km out: 1 m, damage 5).
- `Bolt.tscn` only draws a shot (no collision, no synchronizer), at `Galaxy.shown_tick`; none on headless
  machines.

## Fire events and prediction (W3)

- The server's shot is the real one. `Gun.fire_at` on the server calls `Ship.guns.announce_shot`: a fire event
  (`ShotField.encode_fire`: gun index, tick, origin as doubles, velocity, 41 bytes, unreliable) to the clients
  that know the ship (`ShipSnapshots.recipients`), except its pilot's. Those clients fly it (`Ship.guns._shot_fired`).
- The pilot's own client fires its copy at once (`Ship.is_predicted_here`): `Shot.predicted`, its tick this
  client's, drawn at this machine's tick with the predicted ship (`Bolt.drawn_tick`). Other shots are drawn at
  `Galaxy.shown_tick`, the moment the shooter is drawn. Clients fire no other guns: an NPC's trigger exists only on the server.

## Favour the shooter (W4)

- Each input record carries `view_ticks` (a byte): how far behind its own tick the client was showing other
  ships (`Character._view_ticks`, from `SnapshotClock`). The server's rewind for a remote player's shot is
  `ShotField.rewind_for(server tick, input tick, view_ticks)`, capped at the field's `max_rewind_ticks`
  (default 15, 250 ms; `--max-rewind=MS` via `Galaxy.max_rewind_ticks`, set on each system as it enters), kept
  for the shot's flight (`Shot.rewind_ticks`); NPCs' and the host's shots have none.
  Near a moving body the rewound target moves on with its body, and clients draw other ships' shots relative
  to it (`documentation/star_systems.md`, "Other ships, drawn relative to their body").
- The server keeps each ship's transform for the cap + 2 ticks (`ShotField.record_history`, from
  `System.after_step`). A rewound shot's stretch this tick is moved with each nearby ship from then to now
  (then inverted, per end) and tested against that ship alone (`_hull_hit`); the nearest hit wins.
- Tests: place ships with `Ship.place`, not `global_position` (physics only learns a set position next frame).

## Hits (W5)

- On a hit the server's `ShotField` lowers health (`Ship.take_shot`), emits `hit(shot, target, at)` and the
  shooter announces it (`Ship.guns.announce_hit`: gun, tick, position, 29 bytes, unreliable) to clients that know
  the shooter, its pilot too. Each names the shot by the tick that client knows it by: `Shot.client_tick`
  (the pilot's input tick) for the pilot, the server's fire tick for others. Clients drop it
  (`ShotField.remove_named`) and flash (`HitFlash`). Clients that know the target but not the shooter get a
  struck event instead (`Ship.guns.announce_struck`, 24 bytes, from the target's node): just the flash.
- Server log `Shots in SYSTEM: N fired, M hits` every 5 s (`ShotField.report`). `--fire` (test player) holds
  the trigger once flying.
- Sound: each `Bolt` plays its gun's `AudioStreamPlayer3D` (`Gun.play_fire_sound`) once, the first frame it is
  drawn at or after its fire tick, so another ship's shot is heard as it is seen (no bolts, no sound, when
  headless). `ZoneView` lets the window's camera hear the viewed zone. Polyphony x cooldown must cover the
  sound (Starfury: 5 x 0.25 s, 1.08 s).
- NPC fire (2026-11-29): an NPC pilot's AiPilot sets fire_primary in its input record on the server
  (`ai/CLAUDE.md`, Fighting), so its shots go the players' way: trigger, cooldowns, fire events, server hits.
- Fire events name a gun by its place in `Ship.guns.list()` (every `Gun` under `Guns` at any depth, scene
  order, depth-first; a turret's too), one byte. The Starfury's guns are all direct children, so its
  indices didn't change.
- Turret fire: `ship_systems/workstations/CLAUDE.md`. Not yet: beams, gun tuning.
