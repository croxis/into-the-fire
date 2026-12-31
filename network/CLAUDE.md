# network/

Loaded when working in `network/`. Project-wide rules are in the top-level `CLAUDE.md`. Fog of war is
`fog_of_war.gd` (`FogOfWar`, `Galaxy.fog`: refresh, pictures, contacts; the RPC `Galaxy._contact_lost` stays
on the Galaxy), with `Galaxy.interest`, `Galaxy.contacts` and `Ship.sensor_check`, each ship's side in
`ship_systems/netcode/ship_interest.gd` (`ShipInterest`, `SpaceObject.interest`) and the detection maths in `ships/ship_sensors.gd`.

Not only ships: any `SpaceObject` under a system's `ships` node (`System.add_object`; a jump point, a gate)
is spawned, filtered, detected and shown the same way. Each system's `ShipSpawner`
(`systems/ShipSpawner.gd`) lists every content `ship` and `object` scene as it starts; a scene outside the
content goes in its `.tscn` list, or it exists on the server alone while its crew still reach clients
("Node not found"). Fog of war, sensor targets and the HUD read
`System.get_objects()`; `get_ships()` stays ships-only for flight, AI, docking and snapshots.

## Interest management (fog of war)

Decision: `docs/adr/0004-interest-fog-of-war.md`.

Interest management (N5, `network/interest.gd`, `Galaxy.interest`): the server decides which ships each
client is told about; a ship a client doesn't know does not exist there. The rule is fog of war: the ships
in the player's system that are in their top-level faction's sensor picture (`FogOfWar.pictures_of`: its own
ships and what their sensors detect, `Ship.detected_ships` from each system's 0.5 s scan), plus the ship
they are aboard; none before they have a character. Factions and ships can be kept out of the shared
picture (`excluded_from_picture`; covert wings still see it, one-way; `documentation/factions.md`). Not
yet: sharing pictures between sides, and the host's own player (the server has everything; only in
hyperspace does their HUD mark just what their side detects, `FogOfWar.marks`).

- With no character a client knows nothing, so the join menu asks the server for a faction's spawn points
  (`SpawnService._request_spawn_points`, own side only), and `SpawnService._request_spawn` checks the one picked
  (`SpawnService.check_spawn_point`).
- `FogOfWar.refresh` runs every 0.5 s and at once when a client connects, a ship is launched (after
  it is placed: showing a ship sends its spawn with its transform at that moment) or crew board (Godot
  refuses an RPC to a peer that can't see the node, but not one of a ship's child nodes such as `Comms`:
  send those through `Ship.tell_players` or check `interest` first).
- Detection (`Ship.sensor_check` calls `ShipSensors.detects`; `Sensor`): EM, neutrino and gravimetric fall off with distance squared
  (sensitivity S picks up signals down to 1/S). A ship gives off its base (EM: its subsystems' power use,
  no power system yet) plus what its drive gives off with thrust each tick (`Ship.drive`, `DriveProfile`
  in `ship_systems/drives/`: chemical EM, the default; gravitic gravimetric; esoteric neutrinos). It is
  also seen when it looks wider than the sensor's `visual_acuity_degrees` (default 1); its size comes from
  its own and inner physics bodies' shapes (`ShipSensors.reach`, never areas). At 1 degree a Starfury is
  seen within ~1.4 km, a Hyperion hull ~59 km, Babylon 5 ~510 km.
- A zone's space can dull sensors: `System.sensor_medium` (`SensorMedium`, null = clear). A range factor per
  emission channel (f works like the distance divided by f: the signal times f squared) and a hard visual limit.
  Hyperspace (owner, 2026-12-05): emissions x0.5, fading with the fourth power of the distance past
  15 km (`fades_from_m`, 2026-12-28: a Raider carrier's full burn is seen from 48 km, not 151), nothing seen by eye
  past 3 km (its visual fog's distance); a
  future tachyon channel for beacons keeps full range. Server-side, so fog of war follows; the fog is only a look.
- Lost contacts (N5c): when a ship leaves a client's picture while still in the world, the server sends
  `Galaxy._contact_lost` (its last state); the client records it in `Galaxy.contacts` (`ContactLog`, kept
  after the ghost fades, with when it was last seen) and draws a `GhostMarker` (`contacts/`) in that system:
  it drifts on the last course and fades over `ContactLog.fade_seconds` (30 s); stations stay put for good.
  Both relative to the body it moved with ("body", from the server): beside B5 it stays beside B5.
  The ship's next spawn there ends the ghost (`FogOfWar.regained`). Client log "Lost contact with X".
- Every synchronizer in a ship, crew included, has a visibility filter (`ShipInterest.follow`) and is
  updated only when interest changes (`visibility_update_mode` none; `ShipInterest.update`, the ship's own
  synchronizer first when shown, last when hidden). Godot spawns a node on a peer while the synchronizers
  rooted at it are visible there.
- A ship a client stops knowing is "leaving" for one refresh (snapshots and its other syncs stop; it stays
  on the client), then despawned: unreliable packets sent just before would otherwise arrive after it went.
  Synchronizers that keep a node spawned (the ship's own, crew's) must send nothing unreliable.
- Snapshots and the syncs that aren't part of the spawn start only once the client confirms it has the ship
  (`SpaceObject._have_ship`, from its `_ready` there); a despawn forgets that. Sent at once they overtook the spawn.
- A player's own client sends its `InputsSync` to nobody (`Character.keep_inputs_local`): its input goes
  through `InputChannel`. The server never acts on a remote player's `Inputs` (their client is that
  synchronizer's authority, so a tampered one could write it): `test_request_audit.gd`. New broadcast RPCs (`.rpc()`) on ship
  nodes would reach clients that don't have the ship: send to the clients that know it.
- Godot's synchronizers and spawners send every client the same values. What only one side may know goes to its
  clients apart, by targeted RPC keyed by ID: `CoverBook` (`Galaxy.covers`), the true faction of ships and pilots
  under a hacked transponder's cover (#61). All others are sent `shown_faction_id`; `Transponder.board` disguises
  crew spawn data. Their real rank goes to their own player alone (`own_rank`; owner, 2026-12-30). Refusal texts must not give a cover away either (`AccessRules`).
- Server log "Interest: peer X now knows N ships (+ more, leaving, gone)".
- Hyperspace leaves no ghosts. There a side's ships share only within 30 km of each other
  (`System.share_range_m`, owner 2026-12-27), for players only: NPC raids are tuned on scouts' reports from
  240 km (`Engagement.seen_by_side`).
- Never use a billboard or `fixed_size` for something in a zone: the shader works in floats (16 km steps at B5).

## Quitting

- `network.gd` `_exit_tree` detaches the peer (`multiplayer_peer = null`) before Galaxy is freed (network comes
  after Galaxy in `entry.tscn`; Godot frees children last first). Freed online, the server sent despawns for
  nodes a client never had (fog of war): an error each. Not closed early: a clean DTLS shutdown makes the client
  log TLS errors. Left: a server quitting first sometimes gives the client one `-0x6C00` (its UDP send hit the
  closed port, `bio_send`), about 3 runs in 8.

## Steady links

- `network.gd` `steady(link)` turns off ENet's packet throttle for each connection (server: in
  `_authenticating`, which also tells the client; client: `on_connected`). The throttle is bulk-traffic
  congestion control: after one RTT spike it drops a share of unreliable packets on purpose for seconds,
  down to all of them; our streams are small and carry their own redundancy.

## Requests from clients

- Audited 2026-11-27 (`documentation/netcode.md`, Security): five `any_peer` RPCs plus the pilot's
  `InputsSync`. A new `any_peer` RPC takes the sender from `get_remote_sender_id()`, checks it, and gets a
  test; send to the server with `rpc_id(1, ...)`, not `.rpc()`. Servers run with `server_relay` off
  (`Network.configure_server`).
- Freed ships: a ship destroyed in a fight is freed. Key per-ship records by instance id, and don't pass
  possibly freed ships to typed lambda arguments (both errored every tick).
