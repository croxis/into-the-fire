# Into The Fire — Engine & Game Design

Nov 21, 2026 · @croxis

## Vision and pillars

Into The Fire is a persistent, self-hosted space sandbox set in Babylon 5: combat, piloting and crew first, then an X4-style economy and empire. It is built as a general sci-fi spaceship engine, with Babylon 5 as the default mod.

- **Persistent world, drop-in play.** A server runs like a Minecraft server: no lobbies or matches, join and leave mid-game.
- **One binary, three modes.** Single player, host-and-play, and headless dedicated server on Windows and Linux.
- **Real scale.** Real stars from the star\_field catalog, real planet and ship sizes, Newtonian flight with flight assist.
- **Crew, not just pilots.** Players and NPCs share ships, consoles and a chain of command.
- **Emergent play.** Orders flow down a command hierarchy; NPC and player decisions at every level shape the galaxy.
- **Moddable engine.** Game rules, content and settings are data. Server admins configure almost everything.
- **Inspirations.** X4 (sandbox, empire, map), Babylon 5: I Found Her (hyperspace navigation), Sierra's cancelled Babylon 5: Into the Fire (player progression and hyperspace mechanics), Allegiance (sector view, command).

## Targets and constraints

The targets are reachable with zones, interest management and compact snapshots; bandwidth, not CPU, is the binding limit.

| Area | Target | Notes |
| --- | --- | --- |
| Galaxy | 20–50 star systems, plus hyperspace and generated deep-space pockets | Real stars from star\_field |
| Ships per sector | Up to 100 player and NPC ships | Fine for Jolt; script cost and bandwidth matter more |
| Players per server | Up to 100, hardware dependent | Plausible when spread across sectors; 100 in one sector is the hard case |
| Latency | Responsive to 200 ms RTT | Own-ship control feels instant at any ping; hit fairness degrades above \~150 ms in PvP |
| Coordinates | No player-visible origin shifting | Per-zone origins; doubles give \~2 mm precision at 100 AU |
| Server host | GPU-less VPS, headless | Regular binary with `--headless` |
| Platforms | Windows, Linux | One binary per OS |
| Language | GDScript first | GDExtensions or modules for hot paths when profiling demands |

**Bandwidth budget.** Naive full-rate sync of 100 ships to 100 peers is \~128 KB/s per client, \~100 Mbit/s server upload. Distance-tiered rates, quantisation and visibility filtering must cut this 5–10×.

## Engine and build

One custom Godot 4.7.2 build per OS runs every mode; the mode comes from command-line flags, never from export feature tags.

**Engine build options**

- `precision=double` (large world coordinates). Jolt compiles with `JPH_DOUBLE_PRECISION` in this mode.
- LimboAI module.
- Physics stepping patch (godot PR 76462). Verified: Jolt implements `space_step` and `space_flush_queries` in the 4.7.2 source. Kept for per-zone stepping (see Simulation), not for physics rollback.
- Custom export templates built with the same options, Linux and Windows (MinGW).

**Run modes**

| Mode | Launch | Network peer | Presentation |
| --- | --- | --- | --- |
| Single player | default | `OfflineMultiplayerPeer` | Yes; pause allowed |
| Host and play | menu or `--host` | ENet server, host is peer 1 | Yes, for the viewed zone |
| Dedicated | `--headless --server --config=server.cfg` | ENet server | None |
| Client | menu or `--join=ip:port` | ENet client | Yes |

- Single player is a server with no remote peers: one code path for all modes, like Minecraft's integrated server.
- Visual systems check `DisplayServer.get_name() == "headless"` and stay off: star field, audio, effects, Discord SDK, XR.
- "Open to friends" (swapping the offline peer for ENet mid-session) is a goal that needs a prototype first.
- VR/OpenXR is a real goal; it renders through the main viewport (see Zones).

**Packaging**

- Binary plus base pck (`itf.pck`, or embedded): engine framework, scripts, UI, netcode, simulation.
- Content pcks in `mods/`: Babylon 5 is the default mod, exported from a second preset with `--export-pack`.
- GDExtension libraries (Discord Social SDK and future ones) ship as `.so`/`.dll` beside the binary.
- A headless server still reads visual assets from the shared pck. Measure load time and memory; a stripped server content pck is a later option.

## World model: zones

Every separate physics world is a zone: a `SubViewport` holding its own `World3D`, with its own origin, physics space and navigation map.

**Zone kinds**

- **Star system:** origin at the primary star. Gameplay stays within \~100 AU of it.
- **Hyperspace:** one or more zones flown through between systems (Babylon 5: I Found Her style navigation).
- **Deep space pocket:** generated on demand, removed when empty, regenerated from its seed.
- **Far region:** a separate zone for activity far from the star, so precision holds.
- **Interior:** a ship or station interior for walking characters, created only while occupied. Gives a steady local frame inside moving or spinning hulls.

**Why zones, not one big world.** A double's smallest position step grows with distance from the origin:

| Distance from origin | Smallest position step |
| --- | --- |
| 1 AU | \~0.03 mm |
| 100 AU | \~2 mm |
| 1,000 AU | \~3 cm |
| 10,000 AU | \~25 cm |

The 10,000 AU goal becomes "far regions get their own zone". Ships move between zones on the server; the player never sees an origin shift.

**Rules**

- Zones are plain `SubViewport`s in every mode, never `SubViewportContainer`s.
- No direct node references across zones. Cross-zone links use entity IDs, which keeps a later multi-process server possible.
- Moving an entity between zones is a despawn plus spawn with the same `net_id` on clients.
- The client draws the viewed zone by setting the main window's `world_3d` to the zone's world, with a camera rig following the ship's camera. This works the same for host and client and keeps XR on the main viewport. Secondary views (picture-in-picture, tactical) may use extra `SubViewport`s.
- A remote client receives only its current zone, plus the next one during a jump. The host simulates all zones but presents one.

**Viewing a zone (client)**

- `ZoneView` points the main window's `world_3d` at the viewed zone. Zone `SubViewport`s never render; 3D render scale, MSAA and TAA are set on the main window.
- A camera rig in the main window follows the zone's active camera every frame (transform, FOV, near, far). Game code still chooses cameras inside the zone. In XR the rig is an `XROrigin3D` at the active camera, with an `XRCamera3D` tracked by the headset.
- Input reaching the main window is forwarded to the viewed zone (`push_input`), for zone nodes that read input events, such as the RTS camera.
- HUDs belong to stations. Each console names a HUD scene; a ship names a passenger HUD for players without a console. The client creates only the local player's current HUD, never on a headless server. Flat screen: a `CanvasLayer` on the main window. XR: the same scene in a `SubViewport` on a panel in front of the view.
- In-world displays, such as the Starfury cockpit screens, stay in the ship model as part of the zone's world.

**Travel**

- Jump gates sit near destinations, so in-system travel time stays short.
- Capital ships with jump engines open their own portals; smaller and cheaper craft need gates.
- Gate mechanics can change how systems connect (gates built, destroyed, captured, or rerouted).
- Gaining a jump-capable ship opens more of the galaxy: a progression reward.
- Possession or command handoff keeps players in the action while a ship travels.

## Galaxy generation

A galaxy is built in three data layers on top of real stars: mod definitions, a scenario of hand-placed content, then seeded generation for everything else.

1. **Definitions (from mods):** system templates, station and ship types, faction definitions, placement rules such as "Babylon 5 at L5 of Epsilon III".
2. **Scenario:** canon systems and starting assets at fixed positions. A server or custom start chooses the scenario.
3. **Seeded generation:** fills unscripted systems, belts, deep-space pockets and starting NPC assets.

**Rules**

- System positions come from the star\_field catalog; canon Babylon 5 systems map to their real stars (Epsilon Eridani, Proxima, Sol).
- Each system's seed = hash(galaxy seed, system ID). Adding content elsewhere never changes an existing system.
- Generation code always takes an explicit `RandomNumberGenerator`. The global `randf()` is never used.
- A save stores seeds plus changes (deltas), not whole generated systems. Removed deep-space pockets regenerate identically.
- Planets and moons follow fixed Keplerian orbits computed from game time. Every peer computes them locally; nothing is synced.
- Jump-gate links form the hyperspace graph and can change at runtime.
- Nothing in the base game `preload`s or `load`s content by path. Content is found through a registry keyed by content ID (see Content, mods and saves).

## Star systems and celestial bodies

A star system is one zone at true scale (1 unit = 1 m). Planets stay fixed at their positions for the world's date; moons, stations and jump gates orbit their parents on Keplerian rails. Ships feel the gravity of the body whose sphere of influence (SOI) they are in. Decided 2026-12-06; nothing is built yet.

**Rails**

- Each body has six orbital elements (a, e, i, Ω, ω, M0 at an epoch) and a parent. Position and velocity are pure functions of time, taken from the netfox tick, never from summed frame times. Every peer computes them; nothing is synced.
- Planets are fixed: their elements place them for the world's date, and their heliocentric clock scale is 0. Moving planets later means a non-zero scale (see Moving planets).
- A body's rails use only its parent's mass (μ = G·M of the parent). Bodies sharing an orbit then share its period, so a Lagrange point holds: B5 uses its moon's elements with M0 − 60°.
- Ecliptic Z-up converts to Godot Y-up as (x, z, −y), once at load.
- Bodies are evaluated only when something asks (an occupied SOI, a visible body, the map view) and cached per tick. Moons of a planet nobody is near are not computed.
- Authoring: semi-major axis in AU or km; masses relative to Sol (M☉), Earth (M⊕) or Jupiter (M\_J). G·M comes from the IAU nominal values, so Kepler's third law reads P\[yr\]² = a\[AU\]³ / M\[M☉\]. Systems are `.tres` resources registered as content; bulk real data (JPL tables) is imported by an editor tool; procedural systems are generated from the seed.
- Star masses: from the star\_field catalogue's spectral type (Mamajek mean dwarf table, in M☉); fallback from absolute magnitude, L/L☉ = 10^((4.83 − absmag)/2.5) and M ≈ L^0.25 on the main sequence; canon stars set by hand.

**Ship gravity**

- A ship's acceleration = its SOI body's pull + that body's own rails acceleration. The second term is zero for a fixed planet; for a moon it is the planet's pull on the moon's centre. Without it, ships near a moon fall behind it.
- No star gravity between planets: planets are fixed, so ships would otherwise fall sunward while the planets stay put. The pull (about 7e-5 m/s per tick) would also round off in Jolt's float32 velocities.
- `FlightIntegrator` adds gravity in its velocity step, so own-ship prediction replays it exactly.
- "Stopped" is relative: a ship parked beside B5 moves at 2,257 m/s. Flight assist, the HUD speed, fighters' top speed, AI steering and the docking approach work relative to a local reference velocity (the nearest station's, or the SOI body's). Docking speed is already relative to the carrier.
- Jolt's speed limit is 20 km/s (raised from 10 km/s).
- Surface gravity and landing are far-future features.

**Epsilon Eridani (Ran)**

B5 sits at L5 of Epsilon III and its moon (JMS), in orbit around Epsilon III (dialogue). Canon gives no sizes or distances, so these are chosen. Planet and moon sizes assume Earth's and Luna's densities.

| Item | Value |
| --- | --- |
| Epsilon III | 0.75 g, radius 4,778 km, 0.42 M⊕ (2.52e24 kg) |
| Moon | Luna mass ratio: 3.14e22 kg, radius 1,308 km, 0.125 g, SOI 5,710 km |
| Moon orbit | circular, 33,000 km from Epsilon III's centre, 25.51 h |
| Babylon 5 | circular, 22,000 km from Epsilon III's centre (owner, 2026-12-12, so the gate looks at it against the planet); 2,765 m/s, 13.89 h; outside the moon's SOI |
| B5 in shadow | about 58 min every orbit |
| Epsilon III's pull at B5 | 0.347 m/s²; without gravity a parked ship drifts about 625 m a minute |
| Epsilon Eridani | K2V, 0.82 M☉, 0.74 R☉, 0.33 L☉ |

Epsilon III's distance from the star (1.058 AU in `system_template.gd`) has no source. The real planet Epsilon Eridani b is at 3.5 AU.

**Tachyon beacons**

- A beacon is a component any SpaceObject can carry: jump gates, selected stations away from gates, unmanned buoys (Earth's buoy, for example). Ships with jump engines can travel to any beacon, which supports capital-ship progression.
- A beacon's hyperspace position comes from its host's rails position through the system's well, as a pure function of the tick.
- Proposed well: hyperspace distance from the star anchor = r\_c · ln(1 + r / r\_c), with r\_c = 2 km. It is 1:1 near the centre: 1 AU maps to 36 km, 100 AU to 45.5 km, so a system fits inside half the median gap between stars (about 27 km per light year). A gate moving at 26 km/s moves its beacon about 0.35 mm/s. Earth to Mars is 0.8 to 73 km in hyperspace.

**Rendering (researched, not decided)**

- The double build already renders camera-relative: object and camera origins reach the vertex shader as float pairs (Forward+ and Mobile only). Reverse-Z with 32-bit float depth is the default on Forward+.
- To test first: a camera far plane of about 1e13 m. Upstream rendering breaks past a far/near ratio of about 1e6 in single precision (godot#99986, open); a double build may avoid it.
- Bodies by distance: point sprite, then a ray-traced impostor, then cube-sphere terrain chunks with surface-local origins. One DirectionalLight aimed from the star; eclipses computed in shaders, not shadow maps.
- star\_field places the viewer with `celestial_coords` and must hide the system's own star, which the zone draws as a body.
- Regolith (GDExtension, MPL-2.0) is not adopted: one camera focus per system, tree-wide groups, it rewrites physics state and has time warp. Its `core/` orbit maths is reusable. Of its engine patches, only 0003 (`IN_DEPTH_PREPASS`, `motion_vectors_rigid`) may be worth it once terrain shaders exist.

**Moving planets (deferred)**

Moving planets come much later. A star-centred zone cannot hold them: Epsilon III moves 26 km/s at real time, about 115,000 km/s at 1 game hour = 6 months, and at 26 km/s Jolt's float32 velocity step is about 2 mm/s, so small accelerations are lost. Patched conics do not help, because sped-up bodies' velocities are not physical.

Proposed solution, patched frames (Elite-style frame lock):

- The SOI tree (star, planet, moon, station hub) becomes a tree of regions. A region with ships in it is a zone, created on demand and removed when empty.
- A zone's origin is its anchor body; its axes do not rotate. Ships store position and velocity relative to it.
- Crossing a region boundary is a zone transfer that keeps the ship's velocity relative to its frame. Parent motion is never inherited, so any time scale is safe.
- Gravity in a frame is g(ship) − a(anchor): near the anchor only the tidal part remains (about 1e-6 m/s²).
- Bodies are functions of time, so every zone draws the whole system in its own frame and the map view adds up the frames. Ships in neighbouring regions show as sensor proxies.
- Local orbits keep real time; the heliocentric clock is scaled separately.

To keep this upgrade cheap now: planets keep real elements while fixed; rails return state relative to the parent; code finds positions through a zone or frame, not a global star origin; flight assist is relative to a local velocity.

Open questions for moving planets:

- [ ] What planet motion is for: changing hyperspace route lengths and launch windows (needs a speed-up), or scenery (real time). The time scale per level.
- [ ] Frame lock or Galilean velocity at region boundaries.
- [ ] Region radii against weapon and sensor ranges; fixed hubs or bubbles that merge and split.
- [ ] Interaction across a boundary: sensor proxies only, or weapons too.
- [ ] Making a zone transfer invisible: prediction, snapshots, hysteresis.
- [ ] The sun's direction turning fast at high scales (3° a minute at 4380×), day and night, eclipse timing.
- [ ] Reaching a fast planet: its region sweeps over waiting ships; whether the nav computer plans intercepts.
- [ ] Star gravity between planets.
- [ ] Saves storing the epoch and clock scales.

## Simulation architecture

Game state lives in data records with stable IDs; scene nodes are only the full-detail view of a zone, and visuals attach only where someone is looking.

&#91;embedded content: architecture · data, zones, presentation, replication\]

Zone nodes are spawned from world data when a zone runs at full detail and write their state back; only the viewed zone gets visuals.

**Three layers**

- **World data:** records for entities, characters, factions, orders, economy and intel, held in registries owned by the world instance. Saved, replicated and simulated at any fidelity.
- **Zone simulation:** nodes for entities in full-detail zones (bodies, consoles, guns, behaviour trees). No visuals.
- **Presentation:** meshes, effects, star field, audio, HUD. Attached only to the zone the local player views; never on a headless server.

**Node, Resource or plain object**

| Use | For | Examples |
| --- | --- | --- |
| Node | Exists in a zone, needs per-tick processing or a position | Ships, consoles, guns, zones |
| Resource | Designer- or mod-authored definitions shared by many instances | Ship class, faction definition, doctrine preset, sensor spec |
| `RefCounted` in a registry | Runtime state that changes and is saved | Factions, command units, orders, intel, ownership |

Resources are shared by reference, so runtime state in a Resource leaks between users unless duplicated. No game state in `static var`s: it blocks running a server and a client in one test process.

**Fidelity scaling**

- Each zone runs full physics, reduced rate, or abstract simulation.
- With the stepping patch, zones are stepped manually: `space_set_active(false)` plus `space_step()` per zone at its own rate.
- Empty zones drop to abstract simulation: travel, combat and economy resolved by models over records.
- Jolt steps spaces one after another (each step multithreaded inside), and all GDScript runs on the main thread. The scripting budget per tick is the real ceiling.
- Long term: several server processes, each owning a group of zones, handing ships off through hyperspace.

**Flight model**

- Pure Newtonian with flight assist (Helm PID controllers). A speed limit is optional if testing finds it unfun.
- Ship motion uses a custom integrator: thruster force and torque sums go in, velocity and position come out. Cheap to replay for prediction, identical on client and server.
- Jolt stays for collision detection, contact response and queries.

## Netcode

The server is authoritative; each client predicts only what it controls and interpolates everything else; hits are judged with server-side lag compensation.

**Status: finished 2026-11-27 (owner).** Built: own-ship prediction with eased corrections, tick-stamped snapshots with interest tiers, time dilation and an adaptive input cushion, fog-of-war interest management, DTLS with certificate pinning, the login content check, weapons netcode (fire events, server hits favouring the shooter, per-server rewind cap), steady ENet links, and an audit of every client request. Not part of this step: fog-of-war sharing, power-use signals and range tuning (paused); zone transfer and the map-level interest tier (waiting for more zones); two engine issues in godot-custom (the Jolt job pool warning after stalls, an occasional DTLS error when a host quits first); moving `--max-rewind` into `server.cfg` (server hosting).

**Tools**

| Need | Tool |
| --- | --- |
| Transport | ENet (kept) |
| Login, reliable events (orders, chat, hits, faction changes) | Godot RPCs, `set_auth_callback` |
| Create and remove entities on clients | `MultiplayerSpawner` with a custom `spawn_function` taking `{net_id, content_id, state}` |
| Slow-changing state (health, names, crew seats) | `MultiplayerSynchronizer`, on-change, with visibility filters |
| Tick clock, time sync | netfox `NetworkTime`, `NetworkTimeSynchronizer` |
| Own-ship and turret prediction | Own: `ShipPrediction` and `ShipReconciler` replay the pilot's input with `FlightIntegrator`; `CorrectionSmoother` eases corrections. Turrets not built yet. |
| Smoothing remote ships | Own: tick-stamped snapshots (`ShipSnapshots`), drawn at `SnapshotClock`'s render tick |
| Per-peer visibility | Own: `Interest` and `FogOfWar` decide which ships each client knows; spawns, snapshots and ship RPCs follow it |
| Fire, hit and struck events | Own: `ShotField` events, sent as unreliable RPCs on ship nodes |
| Latency testing | Own: `tests/lag/lag_proxy.py` and `lag_run.sh` (latency, jitter, loss) |

**Not used:** netfox's rollback (`RollbackSynchronizer`, `RewindableAction`), `TickInterpolator`, `NetworkSimulator` and physics driver. Rollback re-runs every tick for every rollback node, and the physics driver snapshots and re-steps a whole physics space, assuming there is only one; our prediction replays only the pilot's own ship with the flight maths. netfox stays for its tick clock and time sync. No other addon replaces this stack for a self-hosted persistent server; Photon Fusion's interest management is cloud-hosted.

**Built in-house**

- **Replication interface.** All game code replicates through one small layer, so per-node sync can later be swapped for one batched snapshot per zone without touching gameplay. Measure first. Packed 80-byte ship snapshots were prototyped and dropped (owner, 2026-11-27).
- **Interest tiers:** built: 30 Hz within 5 km of the ship you're aboard, every 6 ticks out to 25 km, every 16 beyond. Map-level intel (\~1 Hz) for other systems waits for more zones.
- **Lag compensation:** built: the server keeps each ship's transform for the rewind cap plus two ticks (17 ticks at the default 250 ms).
- **Zone transfer:** despawn plus spawn with the same `net_id`; crew moving between ships works the same way. Deferred until more zones exist (owner, 2026-11-26).
- **Content check at login:** built: mod list and versions compared, not just `PROTOCOL_VERSION`; a client with other content is refused.

**Weapons** (netcode done 2026-11-27; the rest is the planned Weapons feature under Current state)

- **Bolts:** built. The trigger rides in the pilot's tick-stamped input, and guns count cooldowns in ticks. A shot is data flown by tick number, not a node. The shooter's client draws its own shot at once; other clients that know the ship get a 41-byte fire event and draw the shot leaving the shooter as they draw it, sound included. The server sweeps each tick's stretch of path, a sphere the bolt's size, against hulls rewound to where the shooter saw them, and sends hit events, plus struck events to clients that know only the target.
- Damage is always server-confirmed; clients may play predicted impact effects.

**Latency behaviour**

- Own flight feels instant at any ping (own-ship prediction). The listen-server host never predicts: it is the server.
- Rewind cap 250 ms by default (owner, 2026-11-26), set per server with `--max-rewind=MS` (0 to 1000; a `server.cfg` setting once there is one). PvP servers may lower it.
- Above \~150 ms in PvP, players will sometimes be hit just after dodging.

**Security**

- The server validates every client request against what the sender's character may do (faction, seat, permissions).
- Handshake tokens are not secrets. Passwords never cross the wire in plain text: all traffic is DTLS-encrypted, and clients pin each server's certificate on first join (trust on first use).

## Server hosting, admin and settings

Almost every rule is a setting with a sane default, editable in `server.cfg` or the in-game UI; admin is a mode a player enters and leaves.

**Settings**

- Layered: engine defaults, then mod defaults, then `server.cfg`, then live changes from the admin UI (saved back).
- Every setting has a schema entry: type, range, default, description, and whether it applies live or needs a restart. The UI is generated from the schema.
- Examples: port, passwords, max players, autosave interval (default 10 minutes), PvP on/off, friendly fire, lag-compensation cap, respawn rules, start options, progression overrides, mod list.

**Dedicated server**

- Flags: `--headless --server --config=<file> --save-dir=<dir>`.
- Console on stdin (read on a thread) plus a remote admin console. LimboConsole stays for clients but is invisible headless.
- Logs to file with rotation.

**Permissions**

- Two separate systems: server permissions (admin, moderator, player) and in-game authority from rank and position.
- Commands declare the permission they need.

**Admin mode**

- A permitted player toggles admin mode; their character is held safely while they act.
- Admin mode sees the true state of the galaxy and can inspect, spawn, teleport, edit settings and run commands.
- Leaving admin mode returns the player to normal play at their character. Admin actions are logged.

**Crash recovery**

- Player characters are journalled to disk on important events, separate from the world autosave.
- After an unplanned shutdown, characters who don't reconnect are docked safely or handed to AI, per server setting.

## Factions and command units

Factions are political or legal bodies; command units are the chain of command inside them. Players can create and reorganise both.

**Faction**

- Examples: Earth Alliance (government) with EarthForce (military) as a child, a corporation, an independent player company.
- Holds stances toward other factions, members, ownership of ships and stations, an intel picture, and a treasury.
- Effective stance(A, B) = the nearest explicit setting found walking up both faction trees. Cached; cleared on any change.
- Runtime `Faction` is a `RefCounted` in a world-owned `FactionRegistry`; mods supply `FactionDefinition` resources as templates.
- Clients get faction data through RPC events plus a full copy on join, filtered to what they may know.

**Command unit**

- A tree of positions (billets): Fleet, ship command, air group, wing, ship stations (helm, weapons, command).
- Each position has a rank requirement and an optional holder (player or NPC). Each unit belongs to a faction.
- Orders flow down positions; reports flow up.
- A ship's crew is a unit attached to that ship. Its stations are positions in the unit.

&#91;embedded content: example command tree · 2 factions, 5 units\]

Units hang under factions; a captain can add a wing, and a unit subtree can break away as a new faction.

**Player-driven organisation**

- Anyone with authority can create units under their own: a capital ship forms a new wing when it gains fighters.
- A faction leader can split off a child faction or secede: Babylon 5 breaking from the Earth Alliance becomes an independent faction keeping the units and assets it controls.
- An independent player faction (X4-style company) controls its own unit layout, ranks and permissions.
- Ownership transfer rules (who may gift or reassign a ship) are faction permissions, not hard-coded.

**Map views and intel**

- Each faction keeps an intel picture: contacts its sensors detected, each with a last-seen time.
- X4-style map and Allegiance-style sector views draw that picture, sent at \~1 Hz to characters whose position grants map access.
- Only admin mode shows the true state.

## Player progression

Progression is promotion through command positions: each step opens more gameplay, but nobody is locked out of lower roles.

**Starts** (server settings and custom starts can override any of these)

- Independent company owner, X4-style.
- Fighter or freighter pilot in a military or civilian faction.
- Custom starts defined by mods or the server.

**Promotion**

- Completing orders and objectives earns merit (an XP-like score) per faction, plus a service record.
- A superior (player or NPC) promotes a subordinate when merit and rank requirements are met. Players can promote their own subordinates.
- Example military path: fighter pilot, wing leader, bridge officer, capital ship captain, fleet command. Paths need not be linear.
- Rank gates which positions a character may hold, and through positions, which orders, ships and map views they can use.
- A fleet commander may still fly a single fighter.

**Possession and staying in the action**

- Under consideration: a player may take control of an NPC character they have authority over, like X4's remote control.
- Server settings decide whether it is on and what it costs.
- In the netcode it is just a change of which peer's inputs drive that character.

**Death**

- Current rule: instant respawn at the nearest friendly station or capital ship.
- Final design open: escape pods, clone or medical rules, or penalties are possible server settings.

## AI and orders

AI runs in three layers at different rates; orders are data objects that players and NPCs receive alike, which is what makes the play emergent.

| Layer | Who | Rate | Method |
| --- | --- | --- | --- |
| Strategic | Faction leadership, high-command players, the god director | Seconds to minutes | Utility AI (candidate: the Utility AI GDExtension) |
| Operational | Captains, wing leaders, ship commanders | \~1 s | Turn objectives into orders for subordinates and stations |
| Tactical | Pilots, gunners, station crew | Every tick, full-detail zones only | LimboAI state machines and behaviour trees |

**Orders**

- Objectives ("claim this system") and individual orders ("destroy this ship") use the `OrderData` / `OrderObjective` model.
- Orders travel down command positions; status, contacts and completion travel up as reports.
- On a multi-crew ship the commander issues station orders (helm: intercept; weapons: engage).
- Players see orders as order and mission UI. NPCs execute them; personality and loyalty can delay or refuse.
- Completing orders earns merit (see Player progression).

**Rules**

- Strategic and operational layers run in every zone. Abstract zones resolve tactics with models.
- AI work is staggered across ticks so 100 ships never think on the same tick.
- AI reads only its faction's intel picture, never the true state.
- The god director is a strategic agent owning event factions (for example an invasion from another galaxy) with a budget for events.

**Chain of command (proposal, 2026-11-29).** Each tier posts orders on the objective board to the tier below, which splits them into its own orders. Owner: a station or capital ship commander can order individuals, but most orders go to wing commanders, who make pilot orders if needed.

- Tiers are the Command unit positions above: top (faction) commander, fleet commander, ship command and air group, wing leader, pilot. A tier's holder is a player or an NPC.
- An order to a unit is claimed by that unit's position holder. The holder splits it into child objectives (a parent link) posted or assigned to its members. Closing a parent closes its children; children report up.
- Skipping a tier stays allowed: today's station commander already assigns DOCK to pilots directly.
- Doctrine outranks orders: `intercept_range` is how far NPCs engage on their own (owner, 2026-11-29), and `retreat_when_hull_percent` beats any order.

*From X4.* X4 joins a ship to one commander with an assignment (Attack, Intercept, Defend, Defend Position, Mimic); the subordinate reads its commander's state, and carrier wings are Docked or Launched ([orders and assignments](https://wiki.egosoft.com/X4%20Foundations%20Wiki/Manual%20and%20Guides/Objects%20in%20the%20Game%20Universe/Orders%2C%20Behaviours%20and%20Assignments/), [combat](https://wiki.egosoft.com/X4%20Foundations%20Wiki/Manual%20and%20Guides/X4%3A%20Foundations%20Manual/Combat%20And%20Weapons/)). Keep our board: explicit postings that players see and claim suit wings that mix players and NPCs.

- Borrow: each assignment as an objective type with targeting params (target, scan radius, size class, leash); per-group toggles (attack on sight, resupply) as doctrine fields; docked and launched as an explicit state, recalled by an order.
- Avoid: groups drifting apart, since Intercept scans 40 km round the commander ([forum](https://forum.egosoft.com/viewtopic.php?p=5259250)), so every claimable objective gets a leash to its anchor.
- Avoid: a reactive-only Defend, reported to answer too late ([Steam](https://steamcommunity.com/app/392160/discussions/0/2253433385446311456)); trigger defence on threat.
- Avoid: commander orders blocking flee ([forum](https://forum.egosoft.com/viewtopic.php?p=5266670)); survival rules sit above orders.

*What the code needs* (review of the code as of 2026-11-29):

| Change | Size | Where |
| --- | --- | --- |
| Parent link on objectives; closing a parent closes its children | Small | `objectives/objective.gd`, `objective_board.gd` |
| Set a wing's `leader_id` in play, with a successor when the leader dies | Small | `factions/faction.gd`, `spawning/` |
| Remove members on death or logout (`member_ids` goes stale today) | Small | `factions/faction.gd`, `spawning/spawn_service.gd` |
| `post()` checks the issuer sits above the faction it posts to | Small | `objectives/objective_board.gd` |
| `CommanderPatrol` counts pilots, not claims | Small | `ai/commander_patrol.gd` |
| One claim per tier, not per pilot (a leader holds the wing's order and its own) | Medium | `ai/crew_orders.gd`, `world/world_replicator.gd` |
| Rank check when taking a Command console (none today) | Medium | `ship_systems/workstations/console.gd` |
| A unit as claimant, its leader splitting the order | Redesign | `objectives/`, `ai/` |
| Positions: code models wings as factions, and Command unit positions don't exist yet | Redesign | `factions/`, `ship_systems/workstations/` |
| A roster of which ships belong to which wing or carrier, kept across death and launch | Redesign | `ships/`, `factions/` |

*Suggested order:* (1) parent links; (2) wing leaders: the station posts to wings and the leader splits PATROL and INTERCEPT for its pilots; (3) fleet commanders on capital ships with X4-style groups; (4) top-tier strategic objectives (defend or capture a system).

Open question: do positions live on factions (wings already are factions) or in a separate unit tree? Owner, 2026-11-29: undecided. ITF is two games in one: a civilian or independent faction plays as an X4-style sandbox; a military faction is progression up the chain of command.

*Recommendation (Claude, 2026-11-29):* a separate unit tree, owned by factions. A faction says who is on whose side (hostility, fog of war, doctrine); a unit says who commands whom. They change at different times: a squadron moves carriers without changing sides, a dead wing leader leaves a vacant post, a sold ship takes its subordinates to a new owner.

- One data model serves both games; a policy per faction type differs. Military: posts from a fixed template, vacant until filled, gated by rank, outliving their holders. Civilian: the owner builds posts freely (a trader and its escorts), no rank, no vacancies.
- Orders go to a post on the objective board, and whoever holds it claims it: player, NPC wing leader or a civilian's escort captain.
- Rule: a unit belongs to exactly one faction, and its members are in that faction or below it.
- Wings stay factions for now (arena hostility and covert wings are about sides); command moves to units with the wing-leader slice.
- The unit tree is plain world data in `WorldState`, beside factions and the objective board, replicated like factions.

**Consoles, crew and access (agreed 2026-11-29; before turrets).** A console's functionality and UI come from its capabilities, and a capability usually drives a system in the ship's scene: an AftTurretStation has a TurretCapability (turns the aft turret on its allowed axes) and a WeaponsCapability (fires its guns). Systems will have their own health, losing function as they are damaged, and sit on hardpoints that can be upgraded: fixed weapons, sensors, comms, engines, thrusters, power, life support, docks, hangars.

- Rank: each faction has an ordered rank ladder; a character holds one rank in it, and a console has a minimum rank. Higher ranks may take lower consoles (a ship's commander may man a turret), never the reverse. Players start at the bottom of the ladder; scenarios set NPC crew ranks.
- Takeover: a player meeting a console's minimum takes it from an NPC, who steps aside and takes the next empty console it qualifies for, or waits as idle crew. Players never displace players.
- Filling: each console has a priority; idle NPC crew aboard fill empty consoles by priority, and the ship's commander can override.
- Seats: a console has a seat count, 1 by default. The ready room (replacing today's Launch button) has unlimited seats; pilots wait and launch from it.
- Switching: a console list on the HUD shows each console, who sits there and whether your rank allows it.
- Server-checked: every console request is validated on the server (sender, aboard that ship, rank).

*Slices.* (1) Consoles, access, switching: rank ladder, seats, takeover, NPC filling, HUD list, ready room on Babylon 5 and the Hyperion (with a bridge and helm). (2) System health and hardpoints. Then turrets. Later, after turrets: a deck-control console with launch and recovery regulation for busy traffic (Babylon 5's rotating hangar takes every sub-capital ship and launches all non-Starfury craft; the Hyperion's bays dock and launch).

## Content, mods and saves

Content is referenced by stable string IDs through a registry, so mods load from pcks and saves survive game updates.

**Content and mods**

- Content IDs like `b5:aurora_starfury`. Saves, network messages and spawn lists use IDs, never `res://` paths.
- Each mod pck has a manifest: ID, version, dependencies, and the content it registers.
- A bootstrap scene in the base pck mounts mods, then loads the menu or world. Autoloads never touch content.
- Verified in 4.7.2: mounting a pack reloads the global `class_name` list and adds its UIDs. Each pack must include its `.godot` class and UID caches, and mount with `replace_files = true`.
- Load order: the last mounted pack wins file conflicts.
- `MultiplayerSpawner` spawnable scenes are added at runtime from the registry.
- Later: servers send required mods to joining clients.

**Saves**

- One SQLite database per world: save-format version, mod list and versions, galaxy seed plus deltas, registries (factions, units, characters, orders, economy, intel), entity records.
- Explicit `serialize()` / `restore()` into versioned dictionaries, with a migration step per format version.
- Autosave interval configurable, default 10 minutes. Character journal saved separately (see crash recovery).

* **Records, not nodes.** World state is saved as plain records with stable IDs (factions, ships, characters, zones), never as packed scene nodes. Records name content by content ID, so renamed scenes and mod overrides don't break saves. Client sync, saves and scenarios share these records.
* **IDs belong to Galaxy.** Faction, ship and character IDs come from the world, not statics. References between records are IDs.
* **Storage behind an interface.** Two backends: SQLite for persistent servers, a text backend for development and tests. SQLite comes from the godot-sqlite GDExtension, built with `precision=double` in godot-ci and locally. Godot types are stored as split columns or `var_to_bytes` blobs; writes run off the main thread.

**Scenarios**

- A scenario is a Resource (`.tres`) listed in the content registry, e.g. `b5:playtest`: factions, systems, ships with faction and position, crew with their consoles.
- The scenario loader turns it into the same records a save loads. A save is the scenario's records plus everything changed since.
- Scenarios stay text so they can be diffed, merged and shipped by mods; saves are binary.

## Testing and CI

Use GUT for tests, run headless in a GitLab test stage before export; GdUnit4 is the alternative if its extra tooling becomes worth it.

**Why GUT:** plain GDScript, simple to learn, headless command-line runner with JUnit XML output, which GitLab shows on merge requests (`artifacts: reports: junit:`). GdUnit4 v6 needs Godot 4.5+ and has a reported headless issue in 6.2.3; check any pinned version.

**Test levels**

1. **Unit:** code without nodes. Stance inheritance, faction and unit tree changes, order breakdown, seeded generation reproducibility, flight integrator maths, save round trips and migrations.
2. **Simulation:** a zone loaded headless for N ticks. "Flight assist stops the ship within N s", "the commander launches the doctrine's fighter count". Locks in PID tuning.
3. **Network:** server and client in one `SceneTree` via `SceneTree.set_multiplayer(api, root_path)`, latency from netfox's simulator. Join, spawn, zone transfer, reconciliation.
4. **Soak:** the exported binary as `--headless --server` plus bot clients for 5 minutes; any logged error fails the build.

UI tests that click controls need `xvfb-run`; everything else runs `--headless`.

**GitLab pipeline**

1. Engine image job: builds the custom editor and export templates (doubles, LimboAI, stepping patch) for Linux and Windows. Runs only when the engine version or patches change; pushed to the container registry.
2. Import job (cached `.godot/imported`).
3. Test job.
4. Export job: binary, base pck, Babylon 5 content pck per OS.
5. Package and release job.

The CI image tag moves from 4.7.1 to 4.7.2. The image's Dockerfile lives in a separate godot-ci repository.

## Current state and gaps

The code base has working flight, docking, launching, respawn and an early command AI; the gaps below are where it differs from this design.

| Area | Today | Design |
| --- | --- | --- |
| Systems | `SubViewportContainer` per system, all sent to every peer | Plain `SubViewport` zones; clients get their zone only |
| Content references | `Galaxy.gd` and `Ship.gd` preload Babylon 5, Hyperion, Starfury by path | Registry with content IDs; playtest setup becomes a scenario |
| Factions | `Resource` with `static var factions`, built locally on every peer; client sends `_next_id` to server | `RefCounted` registry owned by the world, server-only creation, replicated by events |
| Duplicate factions | `factions/factions.tres.gd` with different wings and IDs | Removed |
| Ship flight | `RigidBody3D` forces | Custom integrator, Jolt for collisions |
| Transform sync | Built: tick-stamped snapshots with interest tiers, own-ship prediction | Prediction and snapshot interpolation, interest tiers |
| Bolts | Built: fire events, server-checked hits favouring the shooter | Fire events, server hits |
| Trust | Audited 2026-11-27: every client request (five RPCs and the pilot's input sync) checked on the server; no relay between clients | Server validation of every request |
| Persistence | `save_players()`, `SaveManager` stubs | Versioned world saves and journal |
| Mode selection | `OS.has_feature("dedicated_server")` | Command-line flags and headless check |

**Galaxy refactors (candidates)**

`Galaxy.gd` (394 lines) and `Galaxy.tscn` mix eight jobs. Galaxy should end up as the root of one world: it holds the world's data and its child services, and keeps `Galaxy.find_for(node)`. Rows are in a workable order; each is one reviewable change.

| Refactor | Moves out of Galaxy | Why it fits this game | Size |
| --- | --- | --- | --- |
| Client-only pieces out | Graphics settings (`msaa`, `taa`, `render_resolution`, `update_graphics`) and the join flow (`CanvasLayer/JoinGame`, `_try_show_join_menu`, `_on_join_game_request_*`) go to a client `JoinFlow` node and the display options | Galaxy runs on headless dedicated servers, and nothing on the server path may hold UI or rendering state | Small. **Done 2026-11-27**: graphics in `DisplayManager`, the picker in a client `JoinFlow` (`ui/join_game/`); Galaxy keeps the spawn RPCs and signals |
| Run mode passed in | `get_tree().root.get_node("entry").is_server` (3 places) becomes `multiplayer.is_server()` or a value entry sets | Tests and future multi-world servers can't rely on reaching up to `entry` | Small. **Done 2026-11-27**: Galaxy asks its own `multiplayer.is_server()`; `entry.is_server` is gone, and entry sets a world up from the menu only once hosting succeeded (offline counts as the server) |
| Remove whole-tree pause | `pause_game` / `unpause_game` (`get_tree().paused`) go; pausing is per zone (`ZoneStepper` PAUSED) | A persistent multiplayer world never pauses as a whole | Small. **Done** (found already gone 2026-11-27: no `pause_game` or `get_tree().paused` left) |
| Zone registry | `$Systems` lookups (`_system_node`, `Systems/<name>` paths, `find_pilot_by_network_id`), zone registration with `ZoneStepper`, `player_enter_system` go to a `Zones` node (grows from today's `systems.gd`) | Zones are the unit of stepping modes, interest management (which peers get which zone), hyperspace and deep-space zones, so one owner should know which zones exist and who is in each | Medium. **Done 2026-11-27**: a `Zones` node (`zones/zones.gd`, was `systems.gd`; the node `Systems` is renamed `Zones`) registers zones with `ZoneStepper` and answers `systems()`, `get_system(name)`, `system_for_content(id)`, `player_character(id)`, `characters_of_peer(peer)`; `player_enter_system` stays a Galaxy RPC until Spawn service |
| Spawn service | `first_spawn_player`, `check_spawn_request`, `find_player_character`, `get_spawn_points`, `pick_respawn_ship`, `_on_ship_destroyed`, `player_died`, and the hard-coded `test_system/ships/Babylon 5` go to a server `SpawnService`, with respawn rules as a resource | Death rules are meant to be server-selectable (instant, escape pods, spacesuits), and spawn points will come from faction ships and later inventory | Medium. **Done 2026-11-27**: `SpawnService` (`spawning/`, `Galaxy.spawns`) holds first spawn, spawn points, rejoin and respawn; `RespawnRules` resource (nearest carrier or none, NPCs too or not). No system named: the server picks, so `test_system` is no longer hard-coded. Pilot inputs stay on Galaxy |
| World start | `setup_new_galaxy`, `_start_scenario`, `_on_scenario_scenes_loaded`, `finish_setup_galaxy_*` go to a `WorldBuilder` | A world starts from a scenario today and from a versioned save later; both should feed one path | Medium. **Done 2026-11-27**: `WorldBuilder` (`world/`) validates, builds factions and IDs, loads scenes through `Galaxy.scene_loader` (loading screen, or at once in tests), adds systems and populates; `Galaxy.start_new_world(host_plays)` replaces the `setup_new_galaxy` / `finish_setup_galaxy_*` callbacks. A save loader would feed the same builder |
| World replication | The faction snapshot on join (`_on_peer_connected`, `_rpc_receive_factions`) and `_rpc_sync_time` go to a `WorldReplicator`: snapshot on join, events after | Factions are meant to replicate by events, and interest management needs one place deciding what each peer gets; the play-time sync may simply go, since netfox already syncs the clock | Medium. **Done 2026-11-27**: `WorldReplicator` (`world/`) sends a versioned snapshot (factions) on join, before anything spawns there; clients refuse another version. No events yet: only `member_ids` change after join and no client reads them. `_rpc_sync_time` was already gone |
| World state record | `factions`, `ids`, `game_name`, play time and player records go into a `WorldState` (RefCounted) that Galaxy holds | The target keeps data records apart from scene nodes: saves and the journal serialize this record, and tests build one without nodes. Do after World start | Large. **Done 2026-11-27**: `WorldState` (`world/`, `Galaxy.state`) holds `game_name`, `factions`, `ids` and `PlayerRecords` (logins: player IDs and salted password hashes, no longer on Player nodes); Galaxy's `factions`, `ids`, `game_name` pass through to it. Not serialized yet (save format to build); no play time exists to move |

Not proposed: splitting Galaxy into autoloads (a world must stay an instance, never statics), or an ECS rewrite.

**Bugs found in review**

- `ship_scan_timer` is never added to the tree, so sensor checks never run; `detected_ships` gathers duplicates.
- `Character._player_pilot_id` setter uses `$LimboHSM`; the node is `BrainHSM`, and the setter runs before ready.
- `Character.serialize()` typo: `blackbaord`.
- `Faction.get_wings()` calls `child.typeof(Faction)`, which is not valid.
- `Ship.tscn` still syncs `autospin`, `autobreak`, `target_rot`, `target_pos` on the root; they moved to Helm.
- ~~The `health` setter calls `destroy()` on clients too.~~ Fixed: it destroys only on the server (checked 2026-11-27).
- `_on_button_launch_pressed` calls a `request_spawn` RPC that doesn't exist.
- `Crew.add_passenger` reparents characters across ships, which `MultiplayerSpawner` does not track.
- `@rpc` on static `Faction.new_faction` has no effect.
- `.gitmodules` still lists the removed GdPlanningAI.

*Audit 2026-11-27:* the scan timer, `$LimboHSM`, `blackbaord`, `get_wings`, the stale `Ship.tscn` syncs and the missing `request_spawn` RPC were already fixed, and `Faction.new_faction` no longer exists. Docking now spawns crew through the carrier's spawner, and a full carrier turns ships away (f0cd443). `.gitmodules` was removed too (ae45317).

**Addons**

- Keep: star\_field, netfox, Discord Social SDK (rich presence and join game), LimboAI module, LimboConsole.
- Review: Maaack's options menus, RTS camera, orbit camera, camera preview, monitor overlay, Todo Manager, the LimboAI `demo/` folder.
- Add: GUT.

**Planned features** (future work, not part of the network refactor)

- **Hangar console.** Ship and space-station hangars become a console capability, like Helm and Weapons, so a crew member (player or NPC) runs the hangar from a seat. The ship's or station's launch and landing bays decide which hangar features that console offers: a ship with only launch bays can launch, landing bays add recovery. Today launches need no crew: `Ship.request_launch` asks the carrier's `Spawner` (`find_free_spawner()`, `bays_closed`) directly.
- **Weapons.** Gameplay on top of the finished weapons netcode (fire events, server-checked hits favouring the shooter, sound with the bolt). Not started: NPC and AI fire (AI weapons have been disconnected from consoles since the console refactor; their shots would use the same fire events); turrets, crewed or automatic, with turret aim predicted for its gunner; short hitscan beams, an instant ray against rewound positions; long sweeping capital beams, checked every tick at current server time; weapons on ships other than the Starfury; gun tuning (damage, cooldown, bolt size and growth; only bolt speed, 765 m/s, has been playtested).
- **Fighter UI pass.** A pass over the fighter pilot's HUD. First item, from the arena playtest of 2026-11-29 (the fight felt good, players landed few hits): a leading indicator on other ships, showing where to aim so bolts meet a moving target. NPCs already lead their shots (`AiPilot.lead_point`, with bolts carrying the shooter's velocity), so players can use the same maths. Draw it as `ContactBrackets` draws contact marks, by shape as well as colour, for red/green colourblind players.
- **Ship cameras (refactor).** Owner, 2026-11-29: cameras belong to consoles, and every ship has a default camera used when a console has none or the player is a passenger. Today it is mixed: the Starfury cockpit holds its own three cameras and switches them by hard-coded names; the Hyperion's bridge and helm point at ship-level cameras (`camera_path`, `Console.other_cameras` for its chase camera); passengers and camera-less consoles such as the ready room fall back to `Ship.set_camera`'s passenger camera.

**NPC AI: first pass (proposal, 2026-11-27)**

Goal: the Babylon 5 commander reads its sensors, rates the threat to the station, and wants that many fighters outside. At zero threat it wants 3 fighters within 20 km, on patrol. It says so through objectives that NPCs (and later players) take up. Out of scope: docking, NPC weapons, turrets and any other new gameplay feature.

*Decided 2026-11-27:* the commander only adds fighters in this pass (no recall without docking); docking comes before NPC weapons in a later pass. Pilots ask to launch themselves, like players, as the first step of a patrol. Default patrol routes are authored in capital ship and station scenes; the commander builds one when none fits, and the route travels in the objective. Threat will come from a last-known-contacts memory that decays over time, but stays 0 in this pass (threat is its own later pass). Day one implements the full objective record with behaviour for PATROL only. The commander is whoever sits at `StationCommand` (a chain-of-command system will restrict seats later). Objective records replace the unused `orders/` resources; factions with no relation are neutral, below 0 hostile; the players' HUD list comes after the NPC slices.

*Revised slices, each one reviewable change:*

1. Objective board (records, post or assign, claim, complete, cancel). **Done 2026-11-27** (`objectives/`).
2. Patrol routes in scenes, plus the commander's fallback route. **Done 2026-11-27** (`PatrolRoute`: Babylon 5 Inner loop at 10 to 12 km, Hyperion Escort loop at 4 km; routes relative to their anchor ship).
3. Commander tree: threat (0 for now) to wanted fighters by doctrine, count those present, post a patrol objective with route and slots. **Done 2026-11-27** (`ai/roles/command.tres`, `CommanderPatrol`: Babylon 5 posts 3 slots on its Inner route).
4. AI pilot (fly to a point, follow a route) and NPC inputs from the AI instead of the server's keyboard. **Done 2026-11-27** (`AiPilot`, `InputSource.AI`).
5. NPCs claim objectives by utility, ask to launch, patrol. **Done 2026-11-27** (`CrewOrders`, `roles/crew.tres` and `roles/pilot.tres`: the three Zeta Wing pilots on Babylon 5 fill its patrol of 3). Playtested 2026-11-27 with `ContactBrackets` on the HUD (every known ship bracketed at any range): looked right to the owner.
6. Players see and accept objectives. **Done 2026-11-27** (`WorldReplicator` sends each player what concerns it; `ObjectivesPanel` on the HUD with Accept and Drop).

**Docking (started 2026-11-28).** Owner: ships fly into a bay slowly and they are in; eventually a ship requests docking and faction doctrine plus the ship's and station's settings grant or deny it, which could use the objective system (a clearance as an assigned DOCK objective). Slice one, fly-in docking with every check in `DockingPolicy.refusal` (slow relative to the carrier, same side, not a station or capital, room aboard, carrier accepting): **done**. Slice two, AI docking (the pilot flies to the bay's approach marker on its side, leaves it only once slow, goes in at 15 m/s matching the carrier; Babylon 5 opens on +X, the Hyperion on both +X and -X): **done**. Slice three, recall (the commander assigns DOCK orders home to surplus fighters, NPCs first, and shrinks its posting; docking completes the order): **done** 2026-11-29. Patrol counting: only fighters whose pilots accepted the patrol count; a player flying nearby displaces nobody (owner, 2026-11-29). Ports: Babylon 5's primary port for sub-capital craft is the one under `rotation`; the one directly under its root takes small craft too but is meant for capital ships, docking with the station as in X4 (a future feature; `Ship.small_craft_bays` steers AI small craft to the right port). Later: request and clearance; capital-ship docking; the Hangar console.

*What game AI can and can't do here.* Game AI is hand-written behaviour: every kind of objective an NPC can carry out needs its own code. "Patrol here" and "launch" are buildable now. "Capture this system" or "maximize trade profit" can be stored and shown, but no NPC can pursue them until capture and trade exist as features and someone writes how an NPC decomposes them into concrete steps. So the objective system should hold general objectives from the start, and NPCs should only accept the concrete types they have behaviour for. The hardest part of this pass is not the decision-making but flying: steering a Newtonian ship to a point and stopping there.

*Layers.*

| Layer | Runs | Built with | First pass |
| --- | --- | --- | --- |
| Strategy: commander | \~1 Hz, server | LimboAI BT on the Command console (grows from `ai/roles/command.tres`) | Assess threat, work out how many fighters it wants, post or withdraw objectives |
| Objectives | data, server | Records on a per-faction board | Post (open slots) or assign (one character); claim, complete, cancel |
| Choice: subordinate | \~1 Hz, server | Small in-house utility scorer (considerations as Godot `Curve` resources) inside a BT task | An idle NPC scores the open objectives it can do and claims the best |
| Tactics: execution | per tick, server | LimboAI BT per objective type | Patrol = launch if aboard a carrier, then fly the route |
| Helm | per tick, server | AI pilot writing the helm's throttles | Fly to a point and hold; follow a route |

*Threat.* Sum, over hostile ships the side's sensors detect within a radius of the station, a weight per ship class scaled by distance. Doctrine maps threat to wanted fighters through a curve; threat 0 maps to 3. A fighter counts as present when it is own-side, in space and within 20 km of the station.

*Posting or assigning.* Rule of thumb for an NPC issuer: post when any qualified subordinate will do and the objective has slots to fill ("2 more patrol fighters"); assign when one specific character is needed, or when a posting stays unfilled past a timeout (then the issuer assigns the best idle candidate). Both are the same record with a different audience, so the rule can change without changing the data.

*Utility AI.* No addon: the Godot utility AI addons are unmaintained since early 2024, the C++ one would need a double-precision build, and its behaviour trees duplicate LimboAI. Utility scoring is used where an agent picks between options (an NPC choosing among postings; later, a commander weighing patrol against other needs); behaviour trees do the doing.

*GdPlanningAI (GOAP).* A goal-oriented action planner: an agent searches for the cheapest chain of actions whose effects reach a goal. Maintained (1.0 released Nov 2026, Apache-2.0, one author), GDScript authoring over a Rust GDExtension planner that runs on worker threads. Fit: poor for the commander's fighter count (a continuous mapping, not a sequence of steps) and weak for subordinates choosing postings (no claims, no posting, no delegation: plans are per agent, with no shared or hierarchical plans). Good later for decomposing general objectives ("capture this system" into fleet moves, boarding and so on), run rarely at the strategic layer, with each step carried out by a LimboAI tree. "Maximize trade profit" is an optimisation over time, not a state to reach, so it fits GOAP only loosely. Before adopting it: its prebuilt binaries are untested with `precision=double` (may need a Rust build against this engine), and its notes report a Godot 4.7 crash on exit after the first headless import, which matters for CI and dedicated servers. Not needed for this first pass; revisit when the first general objective gets behaviour.

## Open questions and decisions

**Open questions**

- [ ] Final death design: instant respawn, escape pods, or server-selectable rules?
- [ ] Possession: on by default, and what does it cost the player?
- [ ] Is a speed limit needed once dogfights are playtested?
- [ ] Hyperspace layout: one large hyperspace zone, or segments per region?
- [ ] Is merit tracked per faction, or carried over when a player changes faction?
- [ ] How many full-physics zones fit one server process before splitting into several?
- [ ] Should servers send required mods to joining clients?
- [ ] Optional Steam or Discord identity alongside per-server login?
- [ ] Does swapping `OfflineMultiplayerPeer` for ENet mid-session work with live spawners? Needs a prototype.

**Decisions so far**

| Decided | Decision |
| --- | --- |
| 2026-11-21 | Server authority, own-entity prediction via netfox `RollbackSynchronizer`, interpolation for the rest; no physics-space rollback (later replaced by our own input replay and snapshots: see Netcode) |
| 2026-11-21 | Keep ENet, Godot multiplayer nodes and netfox; build interest tiers, lag compensation and zone transfer |
| 2026-11-21 | Keep the physics stepping patch for per-zone stepping |
| 2026-11-21 | Zones (one `World3D` each) for systems, hyperspace, deep space, far regions and interiors |
| 2026-11-21 | One binary per OS; content in pcks; Babylon 5 as default mod |
| 2026-11-21 | Factions plus command units; map views show faction intel; admin mode shows true state |
| 2026-11-21 | Utility AI for strategy, LimboAI for tactics |
| 2026-11-21 | GUT for testing on GitLab CI |
| 2026-11-22 | Save and sync world state as records with Galaxy-owned IDs, not scene nodes |
| 2026-11-22 | Scenarios are Resources in the content registry, loaded through the same records as saves |
| 2026-11-22 | Saves use SQLite (godot-sqlite, built with doubles) behind a storage interface, with a text backend for development |
| 2026-11-22 | Clients view a zone by setting the main window's world\_3d, with a camera rig (an XR origin in XR); zone SubViewports don't render |
| 2026-11-22 | HUDs are per station and created only for the local player; XR shows them on a panel in front of the view |

**Sources**

- [netfox](https://github.com/foxssake/netfox) and [netfox docs](https://foxssake.github.io/netfox)
- [Photon Fusion for Godot](https://doc.photonengine.com/fusion-godot/)
- [GdUnit4 docs](https://godot-gdunit-labs.github.io/gdUnit4/latest)
- [GUT docs](https://docsearch.algolia.com/mcp/docs/repo/bitwes/gut)
- [Ziva: GUT and GdUnit4 on 4.7.2](https://ziva.sh/blogs/godot-gut-gdunit4-simulate-input)
- Godot 4.7.2 engine source, checked locally: `jolt_physics_server_3d.cpp`, `project_settings.cpp`
