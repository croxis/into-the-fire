---
paths:
  - "ships/Ship.gd"
  - "ships/{orbit_rails,rotating_section}.gd"
  - "ship_systems/netcode/**"
  - "ship_systems/flight/{flight_integrator,carried_hull}.gd"
  - "ships/**/cobra_bay_arm.gd"
  - "characters/input_*.gd"
  - "ship_systems/workstations/helm.gd"
  - "sfx/Thruster.gd"
  - "tests/unit/test_{snapshot,ship_prediction,prediction_clock,correction_smoother,flight_integrator}*.gd"
---
# Ship netcode: prediction and snapshots

How it fits together, for people: `documentation/netcode.md` ("Your own ship", "Other ships", "Lessons learned").
How each class works is in its doc comment. The pilot's input on its way up: `characters/CLAUDE.md`.

## Own-ship prediction

Our own reconciler, not netfox rollback (`docs/adr/0003-own-ship-prediction.md`). The pilot's client flies at once
and records its helms' input (`ShipPrediction`); after each tick loop the server sends the ship's state and the
last input it applied (`ShipReconciler.send_state`); the client replays its input since (`reconcile`) and eases
the correction in (`CorrectionSmoother`). The host never predicts.

- Anything that pushes a ship must give the same result in a replay: work it out from the replayed state and
  tick (`Ship.replay_thrust`, `HelmCapability.assist`, `Ship.forces.total`), never from the node. Flight assist's
  PIDs are proportional only for this reason.
- Work thrust out in the ship's own frame, never from its world orientation: the server and a client add a
  ship to the tree turned differently, and every tick of a turn mispredicted (2026-11-27, `test_thrusters.gd`).
  Lag runs with `--fly` steer, so they catch this.
- An ack doesn't say when its state is from: while inputs are held up the server ticks on without a new one.
  So each state carries its server tick, and the replay starts from the state coasted to the tick our clock
  gives that ack. Without that a 0.4 s stall threw the ship 1.1 km from B5 (46 m a tick; #100). Test stalls
  with `tests/lag/stall_run.sh`.
- Only position is eased, over about 100 ms. Rotation, velocity and jumps over 100 m snap, since thrust follows
  the way the ship points.
- Place ships with `Ship.place`: Godot sends a node's new transform to physics only at the start of the next
  physics frame, after our ticks have stepped the zone.
- While the server holds a ship frozen (a launch arm) the client freezes it too and keeps recording input. On a
  Babylon 5 arm it rides the client's own arm (`held_by_local_arm`); the release costs one eased correction of
  about speed x (render delay + latency).
- A ship the client starts predicting (a launch, taking the helm) is held on the server's states until
  `PredictionClock` settles (`settling`, `hold_tick`), at first from `Ship.spawn_tick`. Predicted at once from the
  spawn, it snapped ~300 m beside B5 (2026-12-09).
- Babylon 5 runs on the clock: its rotating section's angle (not synced) and its arms' poses come from
  `Galaxy.shown_tick`: the server's tick, or the moment a client draws the station.

## Snapshots (other ships)

Motion reaches clients as tick-stamped snapshots, not through the `MultiplayerSynchronizer`, which sends it only
when a ship appears (`docs/adr/0005-snapshots-for-remote-ships.md`). `ShipSnapshots` holds both sides,
`SnapshotBuffer` orders and samples them, `SnapshotClock` (one per `Galaxy`) says which moment to draw.

- A state is stamped with the tick it is at: after tick N's step a ship is at N+1, as rails and shots count it.
- Every 2 ticks within 5 km of the ship the client's player is aboard, every 6 to 25 km, every 16 beyond.
- Snapshots are plain `unreliable`, never `unreliable_ordered`: ENet drops an ordered packet that a later one on
  the same channel overtook, and all ships share it, so under jitter half were lost.
- Send only to clients that confirmed they have the ship (`_have_ship`), or the RPC fails with "node not
  found". `recipients` also skips the ship's pilot and clients that `Galaxy.interest` says don't know it.
- Measure time with `SnapshotClock.local_now` (real time), never the netfox tick: netfox speeds up and slows a
  client's ticks, and doesn't tick before a game starts.
- On a client every ship it doesn't predict, stations too, is kinematic and drawn 6 ticks (100 ms) behind the
  newest snapshot. Its `linear_velocity` reads zero there (on a kinematic body it would be a conveyor belt):
  ask `ShipSnapshots.velocity()`.
- A ship new to a client is hidden until its first snapshot is drawn: its spawn position has no tick.

## Both

- The RPCs (`Ship._receive_state`, `Ship._receive_snapshot`) stay on the ship: Godot routes RPCs by node path.
- Client logs, every 5 s: "Prediction for X: N corrections", and "Drawing X: N ticks behind the newest snapshot, M
  of F frames past it" (about 5 behind is right; frames past it were extrapolated). Once: "First snapshot for X".
- Test lag with `tests/lag/lag_run.sh` (`documentation/testing.md`).
