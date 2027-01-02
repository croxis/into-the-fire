# ships/raiders/

Loaded when working here. Ships in general: `ships/CLAUDE.md`.

## Raider fighter (`raider_figher/raider_fighter.tscn`, `b5:raider_fighter`)

The owner's model and rig (2026-12-08), balanced the same day; `tests/unit/test_raider_fighter.gd`.

- 32 t; centre of mass set at the origin (`center_of_mass_mode` custom), near the delta's centroid.
  Jolt's automatic one, the collision box's centre, sits 0.14 m above the engines and pitched it on
  every burn.
- Hot engines (`Thruster.tscn`, red, `steers` off): two aft engines give 1.75 g (274,586 N each at
  scale 1); the two forward engines share that `max_force`, so at scale 0.15 they push 0.15 of it.
  A main engine sits off the centre line, so any turn it made would push the ship along too.
- Cold jets (`Thruster_Cold.tscn`, scale 0.1, `max_force` 392,266 N: 39 kN each, a seventh of a main
  engine; owner's choice): every turn fires two jets whose pushes cancel, so turns don't drift it.
  Roll: the wingtip up/down jets (x = ±11.815, z = 1.35). Yaw: wingtip fore/aft jets on the leading
  (z = 1.03) and trailing (z = 4.6) edges. Pitch: up/down jets on the centre line at the nose
  (z = -6.2) and tail (z = 3.5); nose and tail sit 6.2 and 3.5 m from the centre of mass so that
  climbing or diving with the wingtip jets (1.35 m aft) doesn't pitch it.
- About 15 deg/s² yaw (180 degrees from rest in about 7 s), 23 pitch, 19 roll (the test prints them). Fore/aft jets join straight burns,
  so a full forward burn is 2 g (owner, 2026-12-31, for raids through the gate, 1.5 g to be tried in game; 1.2 until then; players' and PvE's too). No sideways jets: it can't strafe.
- Partners are mirror images to the millimetre: an asymmetry turns it on straight burns.
- The pilot looks out from the ship's `Camera3D` in the nose and switches to `Consoles/Cockpit/Camera3DChase`. There
  is no cockpit model, so the cockpit's `hud_scene` is the capital helm HUD, `helm_hud.tscn` (owner, 2026-12-23). The cockpit's `Helm` and `Weapons` are bound to
  `Engines` and `Guns` (`system_node_path`), as on the Starfury.
- Two guns in the nose, each with the Starfury's per-gun values (765 m/s, 0.25 s, damage 10: half its
  firepower; a placeholder, the owner tunes guns) and turned half a turn, since guns fire along their +z. A bare
  `Gun.tscn` has no values and fires aft: until 2026-12-13 Raiders never shot.
- It has the Starfury's sensors but for `tachyon_sensitive` 5, so a scout 6 km off a beam is not lost
  (`LostInHyperspace`), and its Helm's `ship` is set (2026-12-13). A fighter with no sensor is
  blind: its NPC pilot never picks a target. A Helm with no `ship` has no flight assist and errors on launch.
- No `TargetRecticles` (removed 2026-12-08): that old node from `cockpit.tscn` calls
  `is_player_pilot()`, which no longer exists, as soon as its console has a camera.

## Raider carrier (`carrier/carrier.tscn`, `b5:raider_carrier`)

The owner's model, in the Sandbox and PvE's waves; 2026-12-22. `tests/unit/test_raider_carrier.gd`.

- 700,000 t: about 6.6 million m³ of hull at the EA freighter's 107 kg/m³ (owner). Centre of mass and
  inertia are set, from the same solids: z = 80, because the cargo pods outweigh the nose; y is the main engine's
  own height, so it pushes straight with no gyroscope. Move the engine and the centre's y goes with it.
- Main engine 0.75 g (owner). Jets 0.1 g sideways and up or down, 100 m before and behind the centre of mass in
  equal strength, so slides don't turn it and turns don't push it: keep them equal and as far apart. The stern pods'
  up/down jets roll it. Braking jets stay under `FLIP_SHARE`: it flips to brake above about 13 m/s.
- `ra_carrier`'s surface 2 (the bay walls) has its own opaque material in the scene. The model's is alpha-blended,
  but its texture's alpha is an X3 mask (34 of 255 all over), so the bay was see-through.
- The bay is open in the collision: four boxes round it and one for the bridge, the drum's cylinder stops at its back wall (z = -55.5).
  The rings are boxes in a circle, the struts capsules, and the 21 racks share one wedge: open space between them.
- Four light turrets (owner: fighters are its main weapon), top and bottom of both cargo pods, a console each:
  `raider_turret.tscn`, the Hyperion's turret model at half size (scaled where it is placed) with two guns, 80
  damage a second in all. They dip 10 degrees: at 0, no turret reaches a target level with the ship. Shots pass
  through its own rings (a ship's shots never hit it). A turret needs a gunner: the waves and the Sandbox seat NPCs.
- `ShipStorage`: 30 spaces (owner, as is its 1,000,000 m³ hold), empty in the scene. The Sandbox stocks 24 Raider fighters and two EA cargo
  shuttles (owner, 2026-12-22), hacked to pass for Earth Alliance ones (`ScenarioShip.hangar_covers`).
- Racks (#58; owner, 2026-12-22): `FighterRacks` (`fighter_racks.tscn`) shows a model on one of 21 racks for each
  Raider fighter in the hangar, for looks only; the rest, and shuttles, stay inside unseen. Clients are sent the
  number alone. In an arena, where craft are unlimited, every rack is full but those of the ships it has out. The
  places are the X3 scene's, evened out, then lowered 5 m to touch (owner) and moved 1 to 3 m forward: straight down,
  the wingtips go into the rack's arms.
- The Sandbox's waits in hyperspace, first 50 km from Proxima's beacon and 3.3 km off the beam to Sol, where Io's ore
  comes in; then it follows the trade and hides from stronger forces (owner, 2026-12-25; `CommanderProwl`,
  `documentation/raids.md`). Never within 15 km of a beacon: a gate opens only for a ship that comes in from outside (`BeaconRoute`), so its own fighters could not
  leave. Its helmsman holds it in place against the current (`KeepOffBeacons`, `ai/CLAUDE.md`; owner, 2026-12-22).
- Raids on the beam (#74; owner, 2026-12-24): four NPC pilots, three fighters every 30 minutes for all carriers
  together: `documentation/raids.md`. Its `em_sensitive` (133) sees a burning cargo shuttle at 15 km in hyperspace.
- Consoles: Bridge needs rank 3, Helm and DeckControl 2, the ready room, ship vendor and turrets none. PvE's Raiders have no rank
  ladder, and a side with none has no rank bar (`Console.refusal`): its wave crews still sit.
- Below half its hull it dumps cargo, as cargo ships do (#62): `documentation/dumped_cargo.md`.

## A new carrier every hour (#60; owner, 2026-12-22)

Sandbox only (`Scenario.arrivals`, `world/CLAUDE.md`): Raiders always come back, until more organic systems exist.
`tests/unit/test_ship_arrivals.gd`.

- No limit (owner). `ScenarioArrival.limit` sets one; it counts every carrier the Raiders have, the first included.
- Each is the first one again: the same scenario entry, so stock, crew, hacked shuttles and 20,000 cr of new money
  (owner). Numbered "Raider Carrier 2" and on; a number is never reused.
- 3.3 km off a beam, where `KeepOffBeacons` leaves it be. Its helmsman holds within 60 m in full currents (105 m/s
  measured), of the 374 m to where its sensor loses the beam.
- Server cost: 24 carriers take 5 ms a tick of the 16.7 there are, 48 take 8 (2026-12-22).
- Raiders shot down come back to the nearest carrier in that system; players otherwise to the one their fighter was
  based at, else the oldest with room (`SpawnService`).

## Playing a Raider (#59; owner, 2026-12-22)

Sandbox only; PvE's Raiders stay closed to players. `tests/unit/test_raider_joining.gd`.

- Ranks: Recruit (new players), Raider, Lieutenant, Captain. Players rise to Lieutenant by merit (`documentation/wing_leaders.md`); Captain is closed to them.
- Any Raider may take a hacked shuttle; its loss is real.
- The carrier sells fighters to Raiders (`Ship.sells_ships`, `Consoles/ShipVendor`) and keeps 12 to lend; shuttles are not for sale. The
  money goes to its fund (20,000 cr at first), which pays for replacements and repairs.
- Shot down anywhere, they wake aboard their carrier at once (`documentation/factions.md`, Coming back).
- They may start under cover at any station with a market, carrier or not (`UndercoverStart`): the station's faction
  is their cover, and a lent fighter in its hangar is hacked to match. It stays the Raiders' and there is one per
  player (owner). Warships near the stations can still scan it (owner: keep the risk).
- Every ship has a `Transponder`, unfitted, from `Ship.tscn` (see `ship_systems/transponder/transponder.gd`).

## Hacked transponder (`ship_systems/transponder/transponder.gd`, #61)

- `faction` is the truth, on the server. Judging another side's ship or pilot (hostility, docking, trade, HUD), ask
  `faction_to(viewer)`. Never send a ship's or pilot's `faction_id` to every client: `shown_faction_id`.
- Every ship's scene has the node, unfitted, inherited from `Ship.tscn`: a scene of its own would tell a client which are hacked.
- Read within 500 m by sensors with `leak_sensitive` (fighters, warships; a placeholder). Stations have none
  (owner: docking queues would catch players through no fault of theirs); shuttles have their own suite without it.
- Seen docking with a Raider ship blows the cover; only a docking nobody saw restores it (owner, 2026-12-22).
- A lost fitted shuttle's replacement comes fitted too (owner, 2026-12-22, while carriers are free and unlimited).
- Sold to a station it stays fitted, for its next owner (owner, 2026-12-22). Flown by the cover's own side it hides
  nothing (`Transponder.cover`).
