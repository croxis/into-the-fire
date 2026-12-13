# ships/raiders/

Loaded when working here. Ships in general: `ships/CLAUDE.md`.

Raider ships for PvE (`documentation/scenarios.md`). `raider_carrier.tscn` is still a tinted Hyperion
stand-in (`HullTint`); `raider_fighter.tscn` here is the old tinted-Starfury stand-in, no longer in the
manifest.

## Raider fighter (`raider_figher/raider_fighter.tscn`, `b5:raider_fighter`)

The owner's model and rig (2026-12-08), balanced the same day; `tests/unit/test_raider_fighter.gd`.

- 32 t; centre of mass set at the origin (`center_of_mass_mode` custom), near the delta's centroid.
  Jolt's automatic one, the collision box's centre, sits 0.14 m above the engines and pitched it on
  every burn.
- Hot engines (`Thruster.tscn`, red, `steers` off): two aft engines give 0.5 g (78,453.2 N each at
  scale 1); the two forward engines share that `max_force`, so at scale 0.15 they push 0.15 of it.
  A main engine sits off the centre line, so any turn it made would push the ship along too.
- Cold jets (`Thruster_Cold.tscn`, scale 0.1, `max_force` 392,266 N: 39 kN each, half a main
  engine; owner's choice): every turn fires two jets whose pushes cancel, so turns don't drift it.
  Roll: the wingtip up/down jets (x = ±11.815, z = 1.35). Yaw: wingtip fore/aft jets on the leading
  (z = 1.03) and trailing (z = 4.6) edges. Pitch: up/down jets on the centre line at the nose
  (z = -6.2) and tail (z = 3.5); nose and tail sit 6.2 and 3.5 m from the centre of mass so that
  climbing or diving with the wingtip jets (1.35 m aft) doesn't pitch it.
- About 15 deg/s² yaw (180 degrees from rest in about 7 s), 23 pitch, 19 roll (the test prints them). Fore/aft jets join straight burns,
  so a full forward burn is about 0.75 g. No sideways jets: it can't strafe.
- Partners are mirror images to the millimetre: an asymmetry turns it on straight burns.
- `Consoles/Cockpit/Camera3DChase` is the pilot's only view (its `camera_path` and
  `other_cameras`); there is no cockpit camera yet. The cockpit's `Helm` and `Weapons` are bound to
  `Engines` and `Guns` (`system_node_path`), as on the Starfury.
- Two guns in the nose, each with the Starfury's per-gun values (765 m/s, 0.25 s, damage 10: half its
  firepower; a placeholder, the owner tunes guns) and turned half a turn, since guns fire along their +z. A bare
  `Gun.tscn` has no values and fires aft: until 2026-12-13 Raiders never shot.
- It has the Starfury's `sensor` and its Helm's `ship` is set (2026-12-13). A fighter with no sensor is
  blind: its NPC pilot never picks a target. A Helm with no `ship` has no flight assist and errors on launch.
- No `TargetRecticles` (removed 2026-12-08): that old node from `cockpit.tscn` calls
  `is_player_pilot()`, which no longer exists, as soon as its console has a camera.
