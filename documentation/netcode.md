# Netcode

How the game keeps a server and its clients in step: what each machine simulates, what crosses the
network, when, and why. For the per-folder detail an agent needs while editing, see the `CLAUDE.md`
files in `ships/`, `characters/` and `network/`, and `.claude/rules/ship-netcode.md` (the code:
`ship_systems/netcode/`); this page is the overview.

**Status:** the netcode step finished on 2026-11-27. Outside it: fog-of-war sharing, power-use signals and
range tuning (paused); moving ships between systems and the map-level interest tier (waiting for more
zones); an occasional DTLS error when a host quits first (engine, godot-custom); `--max-rewind` moving into
`server.cfg` (server hosting).

## The shape of it

One machine is the **server**: it runs the real simulation, decides everything that matters and
tells clients what happened. A **client** never decides an outcome. It sends its player's input and
shows the world as well as it can while it waits for the server to confirm.

A client sees three kinds of things, each handled differently:

| What | How it reaches the client | How it is shown |
| --- | --- | --- |
| The ship your player flies | Your input goes up; the server sends back its state for your ship | Flown at once on your machine (**prediction**), corrected when the server's state disagrees |
| Every other ship and station | Tick-stamped **snapshots** of position and velocity | Drawn about 100 ms in the past, smoothly between snapshots |
| Slow-changing state (health, names, crew seats, factions) | Godot's `MultiplayerSynchronizer` (on change) and reliable RPCs | As it arrives |

The **host** of a listen server is the server, so it has no latency: it never predicts.

Transport is ENet through Godot's high-level multiplayer. netfox 1.35 supplies the tick clock and
time sync; its rollback is not used. Prediction, snapshots and interest management are our own.

## Time

The simulation runs in **ticks**, 60 a second, inside the physics frame (netfox `NetworkTime`, with
`sync_to_physics`). Each tick runs in a fixed order:

1. `before_tick`: characters hand this tick's input to the helm of the console they sit at.
2. `on_tick`: ships run their helms, then fly (`Ship._rollback_tick`).
3. `after_tick`: `ZoneStepper` steps each star system's physics space. On a server, a system without a player
   takes one step of four ticks every fourth tick (`zones/CLAUDE.md`).

After a loop of ticks, `after_tick_loop`: the server sends pilots their ship's state and everyone
their snapshots; the server also checks pilots' input queues for a backlog.

There are three clocks to keep apart:

- **The server's tick**: the truth.
- **A client's netfox tick**: netfox keeps it near the server's, stretching the client's clock a
  little to catch up. A client can also run a few milliseconds *ahead* of it (time dilation, below).
  It is not steady, so nothing that measures arrival times uses it.
- **The moment a client draws other ships at** (`SnapshotClock`): about 100 ms behind the newest
  server tick it has heard of, measured against the machine's real-time clock
  (`SnapshotClock.local_now`).

`Galaxy.shown_tick(node)` gives "the server tick this machine is showing now": the server's own
tick, or a client's drawn moment. Anything that moves on a schedule rather than by physics (Babylon
5's rotating section, its launch arms) uses it, so every machine shows the same pose for the same
moment.

## Joining

1. **Login.** `network.gd`: the server sends its protocol details and its content signature; the
   client checks them (`check_server_info`) and sends a login with its own; the server checks that
   (`check_login`, never logged: it holds passwords) and completes the handshake. The content
   signature (`ContentRegistry.signature`) lists each manifest loaded, in order, with a hash of the
   file: a client with other mods, other versions of them or another load order is told what
   differs and can't join, rather than breaking later on content IDs it doesn't have.
2. **Factions.** The server sends a world snapshot with the faction tree as plain data
   (`WorldReplicator.send_snapshot`, `FactionRegistry.to_data`).
3. **Nothing else, yet.** A client with no character is told about no ships at all (fog of war). The
   join menu asks the server for a faction's spawn points (`SpawnService._request_spawn_points`, names
   only, own side only) and the server checks the pick (`SpawnService.check_spawn_point`).
4. **Spawning in.** The server puts the player's character aboard; their client is then told about
   the ships its side can see, and they spawn there.

Ship scenes are loaded, and their collision shapes built, in the first frames after startup
(`Content`, one ship a frame): the first instantiate of a ship would otherwise read it from disk and
have Jolt build its hull shapes, half a second of frozen ticks.

A player who disconnects keeps their character in the world with neutral controls (a one-seat craft
brakes to a stop). Logging back in with the same name resumes it (`SpawnService.resume`).

## Your own ship

### Input up

Your client stamps each tick's input with its tick number and sends it unreliably, each packet
repeating the last four inputs so a lost packet loses nothing (`InputChannel`,
`Galaxy._submit_inputs`). It goes to the Galaxy, not your character: the server finds your pilot from
the connection (`Galaxy.inputs_from`), so inputs still in flight when your ship is destroyed are
quietly dropped rather than sent to a node that's gone. The server queues them and applies exactly
one per tick, in order.
Each input is 29 bytes on the wire (`InputChannel.encode`: tick, two float32 vectors, a byte of
toggles); sent as Dictionaries they were about 200, and the client uploaded 55 kB/s. Its vectors are
rounded to float32 when made (`make_record`), so the client flies exactly what the server decodes.

Packets arrive in clumps, so the server keeps a small **cushion** of inputs before using them (2 to
8 ticks, growing when it runs dry and shrinking after a steady spell). Two things can go wrong, and
each makes your client's guess a tick wrong. What is corrected is what you steered differently in that
tick, and a few metres while the client's clock follows, not the ship's whole motion (see below):

- **A hold**: the queue ran dry, so the server repeated your last input for a tick you never flew.
- **A skip**: a backlog built up, so the server dropped your oldest input.

**Time dilation** keeps both rare. With each state, the server reports how many of your inputs are
queued and its cushion; your client runs very slightly faster or slower than real time (at most
1.5%, `InputLead` steering `NetworkTime.lead_seconds`) to keep the queue one above the cushion. So
the queue drains or fills smoothly. The server still skips a real backlog (after a stall), checked
once per loop after its ticks.

### State down, and corrections

Your client flies your ship at once, recording each tick's input. After each tick loop the server
sends your ship's state and the last input it applied (`ShipReconciler.send_state`). Your client goes
back to that state and replays its own input since (`ShipReconciler.reconcile`): if the result
differs from where it had you, that is a **correction**. Flight assist is worked out again during
the replay from the replayed speed and spin, as the server did.

The state also says which server tick it is from. Usually that follows from the input it includes, but not
while something stalls: with your inputs held up, the server repeats the last one and moves on. Your client
first moves the state, at its own speed and spin, to the tick that input normally ends at
(`ShipReconciler._coasted`), so both ships are compared at the same moment.

A position correction is eased in over about 100 ms (`CorrectionSmoother`). Rotation and velocity
snap, since thrust follows the way the ship points.

While the server holds your ship (on a launch arm), its state says so: your client holds it too and
keeps recording input for when it is let go. On Babylon 5 it rides your own client's arm, drawn with
the station, until the server releases it; prediction then takes over, with one eased correction.

## Other ships

After each tick loop the server sends each ship's position, rotation and velocities to the clients
that know it, stamped with the server tick that state is at: after tick N's step, N+1, as rails and shots count it
(`ShipSnapshots`, the RPC `Ship._receive_snapshot`).
How often depends on distance from the ship the client's player is aboard (**interest tiers**):
30 a second within 5 km, every 6 ticks to 25 km, every 16 beyond.

Snapshots are sent unreliable and unordered. `SnapshotBuffer` puts them back in order, so a late one
still fills its gap.

A client draws each other ship about 100 ms in the past: between the two snapshots either side of
that moment it follows a curve matching both positions and both velocities, so a turning ship does
not cut corners. Past the newest (a late or lost snapshot) it carries the ship on for up to 250 ms.
The ship is kinematic on the client: physics doesn't fly it, but other bodies still hit it.

## Weapons

The server's shots are the real ones; clients only draw them. The design favours the shooter: what you
saw when you fired is what the server checks. Detail for agents: `ship_systems/weapons/CLAUDE.md`.

- **The trigger rides in your input.** It is a bit in each tick's input record, so the server fires your
  guns on the tick it applies that input. Cooldowns count ticks, so both machines agree when a gun fires.
- **Shots are data, not physics.** A shot is a straight line (origin, velocity, the tick it was fired),
  moved by tick number. Every machine that knows a shot puts it in the same place for the same tick.
- **Your own shots appear at once.** Your client fires its copy when you press the trigger, drawn with
  your predicted ship. Other clients that know your ship get a 41-byte fire event and draw the shot at
  the moment they draw your ship, so it leaves your guns as they see them.
- **Hits are the server's, checked as you saw them.** With each input your client says how far behind
  its own tick it was drawing other ships. The server rewinds targets to that moment for your shots (at
  most 250 ms back by default; a server sets its own with `--max-rewind=MS`), keeping each ship's
  transform for that long plus two ticks. The cost of favouring the shooter: a target can be hit just
  after it reached cover on its own screen.
- **A hit** lowers the target's health (synced; at zero the server destroys it) and goes as a 29-byte
  hit event to the clients that know the shooter. Each drops that shot and shows a flash. Clients that
  know the target but not the shooter (fog of war) get a 24-byte struck event, just for the flash.
- **Sound** plays when a bolt is first drawn, so you hear another ship's shot as you see it leave its
  guns, not when its fire event arrives a few ticks earlier.
- Server log: `Shots in SYSTEM: N fired, M hits` every 5 s while anything fired. `--testplayer --fire`
  holds the trigger once flying, for lag runs.

## Who is told what: interest management and fog of war

The server decides, per client, which ships exist on that client at all (`Interest`, refreshed by
`FogOfWar` every 0.5 s and at once when that changes). The rule is fog of war: the ships in the
player's system that their side's sensors see, plus the ship they are aboard. A ship a client isn't
told about is not on its machine, so a modified client can't reveal it. Detection, exclusions and
lost-contact ghosts are described in `network/CLAUDE.md` and `documentation/factions.md`.

How a ship appears and disappears on a client:

- Every synchronizer in a ship, crew included, asks `Interest` whether the client should have it
  (`ShipInterest.follow`). Godot spawns a node on a client while its own synchronizer is visible
  there, and despawns it when not.
- Snapshots and the other syncs start only once the client confirms it has the ship
  (`Ship._have_ship`): sent at once, they overtook the spawn and found no ship.
- A ship that drops out of view is "leaving" for one refresh (no more snapshots) before it is
  despawned, so nothing sent just before can arrive after it is gone.
- Godot refuses an RPC to a client that can't see the node. Any message to the clients about a ship
  must go to the clients that know it, never `.rpc()` to everyone.
- That only covers nodes Godot itself spawned or syncs, such as the ship. An RPC of one of its child nodes
  (`Guns`, `Comms`, `Crew`) is sent whatever the client has, and fails there, so the sender checks first:
  `Ship.tell_player` and `tell_players` do for players aboard, `ShipSnapshots.recipients` for shots.

## Security

- The server validates every request a client makes against what that player's character may do.
- Never trust an ID a client sends: the sender is `multiplayer.get_remote_sender_id()`.
- What a client can send (audited 2026-11-27, twelve since 2026-11-30): `any_peer` RPCs and its own
  `InputsSync`.
  - `SpawnService._request_spawn` and `_request_spawn_points` (logged in, a faction that takes players, a
    valid spawn point, not already in the world), `Ship.crew.request_launch` (aboard that carrier),
    `Galaxy._submit_inputs` (to the sender's own pilot; size, shape and ticks checked; the rewind a
    client claims is capped), `Ship._have_ship` (only for a ship the server has it hold).
  - `WorldReplicator._request_claim` and `_request_release` (the objectives panel's Accept and Drop: the
    pilot and side come from the connection, the board checks the claim).
  - `Ship.crew.request_console` and `request_leave_console` (consoles: the sender's character must be aboard
    that ship; the path must be relative and lead to a `Console` under its `Consoles`, and
    `Console.take` checks side, rank and seats).
  - `Ship.comms.request_docking` and `cancel_docking` (comms: for the ship the sender's character is aboard;
    `DockingPolicy.request_refusal` checks side, size and system, the deck queues or clears it).
  - `Ship.comms.request_escort` and `cancel_escort` (comms: no arguments; for the ship the sender flies.
    `EscortRequest.refusal` checks its side, system and range, and that fighters are free).
  - `Ship.crew.request_priority` (the captain's priority target: the sender must be aboard, seated at a
    console with a CommandCapability; the ID must be a ship this ship detects, or 0 to clear).
  - `Ship.crew.request_access_view`, `request_set_access`, `request_crew_list` and `request_make_captain` (the
    captain's access: the sender must be aboard; `ShipCaptain` checks they are captain, or the faction's leader
    naming one).
  - `DeckControlCapability.command` (the deck controller's buttons: only the player seated at that deck
    console is heard; the ids only pick ships and pilots from the server's own queues).
  - `Market.request_trade` (the sender must be at the helm of a ship held at that station's dock, or aboard the station
    with a ship kept there that they may use, and not hostile to it; the good, amount and total are checked against stock, hold and money,
    and a trade happens whole or not at all).
  - `Purse.request_terms` (a faction leader's share and cargo limit: `FactionLeaders.set_terms` checks that the sender
    leads their faction, and keeps both numbers in range).
  - `LedWings.request_summon`, `request_order`, `request_join` and `request_leave` (wings: whose they are comes from the
    connection; rank, place, money and side are checked, an order only from the wing's leader and for one of its members.
    A target's ID is looked up only among the ships the leader's side sees: any other gets the same answer as a made-up one.
    Refusals to join never say that a wing of another side exists).
  - `DumpedCargo.request_pickup` (dumped cargo: no arguments; the server must have told the sender's client of that
    container, and the ship is the one the sender flies: near it, slow beside it, with room).
  - `InputsSync`: the pilot's client is its authority, so the server accepts what it syncs into the
    character's `Inputs`, and never acts on it: a remote player flies only from their input channel.
  - Godot accepts no RPCs from a peer before its login completes.
- Servers don't relay between clients (`Network.configure_server`: `server_relay` off): a client's RPCs and
  synced values reach the server only, and clients aren't told about each other.
- Logins are never logged.
- All traffic is encrypted with DTLS (ENet's own support: `Network.secure_server`, `secure_client`), so
  passwords and everything else are unreadable to anyone watching the network. The server's key and
  self-signed certificate are made on its first start and kept in `user://` (`ServerIdentity`).
- Clients check the server is the one they joined before, as SSH does (trust on first use): the server
  sends its certificate with its details, and the first time a client joins a server (by address and
  port) it remembers it in `user://known_servers.cfg` (`KnownServers`). Later joins hand it to DTLS,
  which refuses a server that can't prove it holds that certificate's key, so someone pretending to be
  the server can't read the login. The first join is trusted as it is. ENet doesn't say why a join
  failed, so the client then checks whether a server answers there at all (`Network.answers`). If one
  does, its certificate changed (another computer, or a new `user://`): the player may trust the new
  one, which forgets the old, or cancel.
- A client without encryption can't connect at all.

## Testing under lag

Two processes on one machine have no latency. `tests/lag/lag_proxy.py` is a UDP proxy that adds
delay, jitter and loss; `tests/lag/lag_run.sh LATENCY JITTER LOSS SECONDS [TEST PLAYER FLAGS]` runs a
headless server and a headless test player through it and prints the reports below. See
`documentation/testing.md`. A headless test player gives no input, and a headless server renders
nothing: input-dependent and rendering problems need a window.

What the logs tell you:

| Log line | Where | Healthy |
| --- | --- | --- |
| `Input from X: H held, S skipped, Q queued, cushion C` | server, every 5 s | 0 held and 0 skipped once flying; queued near the cushion + 1 |
| `The server fell behind: no ticks for M ms` | server, at most every 5 s, only with players connected | Absent. At a ping spike: with it the server stalled, without it the network or the client did |
| `Prediction for X: N corrections, largest D m` | client, every 5 s, only when there were some | One at launch (the arm's release), then rare and small |
| `Drawing X: N ticks behind the newest snapshot, M of F frames past it` | client, every 5 s | About 5 behind (6, less the time since the last arrival); few frames past it |
| `Interest: peer X now knows N ships (+ more, leaving, gone)` | server, on change | Matches what that player's side can see |
| `Traffic: sent S kB/s (P packets/s), received …; peer X: R ms, L% loss` | both, every 5 s (`TrafficReport`); while nobody is connected only with `--log-detail` | See below |

Measured at 75 ms latency, 15 ms jitter and 2% loss, one client near Babylon 5 and two other ships
(November 2026): the client sends 7.8 kB/s (66 packets/s, its input) and the server sends that client
about 20 kB/s (snapshots, 30 a second for each nearby ship, then Variants of doubles at about 170 bytes
each; since the snapshot packing they are 84 bytes of state plus the tick and turrets, `ShipSnapshots.encode_state`).
These are ENet's bytes; DTLS adds about 30 a packet.

## Lessons learned

Each of these cost a debugging session; the code and its tests now guard against them.

- **Godot sends a node's new transform to physics only at the start of the next physics frame.** A
  correction set between ticks was overwritten by the zone step. `Ship.place` sets it in Jolt too.
- **`unreliable_ordered` drops any packet that a later one on its channel overtook,** across all RPCs
  sharing the channel. Under jitter half the snapshots were lost; they are now unordered.
- **netfox's client tick is not a steady clock.** Measuring snapshot arrivals against it drew ships
  ahead of their snapshots. Real time is used instead.
- **ENet's packet throttle drops unreliable packets on purpose after one slow round trip.** A client's
  long frame boarding a ship made it drop up to all of a pilot's inputs for seconds: holds, then skips.
  Each link is now kept steady (`network.gd` `steady`).
- **One time-sync sample taken across a long frame pulled netfox's clock for seconds.** Its reply waited
  out the frame, so it looked 670 ms slow and 330 ms off, and netfox weighted slow samples most: the
  client ran 12% slow, then fast. Samples far slower than the best are now left out (an ITF patch in
  `addons/netfox/network-time-synchronizer.gd`).
- **A spawn carries the node's state at the moment it is shown.** A ship shown as it entered the world
  appeared at the origin and snapped 5.8 km.
- **A server that falls behind runs several ticks in one frame,** with what arrived meanwhile already
  queued. Checked in the first of them, that looked like a backlog.
- **Beside Babylon 5 everything moves 46 m a tick, so a mistake in time looks like a jump in space.** In a
  0.4 s stall the server flew on without new input; the client took those 20 ticks as 0.9 km of extra
  flight, then took them back. On the server the ship had never left its place beside the station.
- **Loading a scene on a worker thread while the main thread loads it, or its scripts, deadlocked or
  failed to parse.** `Content` and the loading screen load on the main thread.
- **Jolt builds a concave hull shape the first time a body uses it** (Babylon 5's: 277 ms). `Content`
  builds them at startup.
- **A VoxelGI node in a ship froze every machine that drew one,** each time one appeared. Ships carry
  none.

What is planned but not built (NPC and turret fire, moving between systems)
is in the design doc linked from `CLAUDE.md`.
