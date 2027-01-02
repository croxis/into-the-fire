# Star systems

A star system is one zone at true scale (1 unit = 1 m). Its star, planets, moons, stations and jump
gates are bodies on Keplerian rails: their positions are worked out from the netfox tick on every
machine, so nothing about them is synced. Design and decisions: the design doc, "Star systems and
celestial bodies". The maths: `addons/kepler/README.md`.

Planets are fixed for now (`time_scale` 0). Moons, stations and gates orbit their parents.

## The pieces

| Piece | Where | What it is |
| --- | --- | --- |
| `CelestialSystem` | `addons/kepler/celestial_system.gd` | A system's bodies, as a resource; `validate()` lists problems. |
| `CelestialBody` | `addons/kepler/celestial_body.gd` | One body: id, parent, mass, radius, orbit, flags. |
| `OrbitElements` | `addons/kepler/orbit_elements.gd` | Its orbit round the parent: six elements. |
| `Ephemeris` | `addons/kepler/ephemeris.gd` | Where the bodies are at a time; SOI, gravity, "stopped". |
| `System` | `systems/system_template.gd` | The zone. `celestial_system_id` names its bodies; it builds `ephemeris`. |

Ran is the example: bodies `systems/ran/epsilon_eridani.tres` (`b5:epsilon_eridani`), zone
`systems/ran/ran.tscn` (`b5:ran`), checked by `tests/unit/test_ran_system.gd`.

## Names

A zone's `star_name` is its star's name in the catalogue and places it in hyperspace; don't change it to
rename a system. Players read `display_name` over it (`System.title()`): Ran's is "Epsilon Eridani".

## Making a new system

1. **The bodies.** In the FileSystem dock, New Resource → `CelestialSystem`; save it next to the
   system's other files (`systems/<name>/<star>.tres`). In the Inspector add one `CelestialBody` per body
   to `bodies` (the order doesn't matter).
2. **The zone.** New Inherited Scene from `systems/system_template.tscn`, saved as
   `systems/<name>/<name>.tscn`. Set `celestial_system_id` on its root to the bodies' content ID.
3. **Register both** in the mod's manifest (`content/babylon5.cfg` for Babylon 5). Content IDs share
   one namespace across kinds, so the zone and its bodies need different names; Ran uses the zone's name
   for the zone and the star's for the bodies:
   ```ini
   [system]
   ran="uid://..."

   [celestial_system]
   epsilon_eridani="uid://..."
   ```
   Use the `uid://` from the first line of each file. Changing a manifest changes the content
   signature: clients with an older copy are refused at join.
4. **Load it** from a scenario's `systems` list (`documentation/scenarios.md`).
5. **Test it**: a test like `test_ran_system.gd` that loads the bodies by content ID, checks
   `validate()` is empty, and checks the numbers that matter (distances, periods, which SOI a station is
   in). A file made outside the editor needs `$GODOT --headless --path . --import` once before tests can
   find its `uid://`.

## Writing a body

| Field | Meaning |
| --- | --- |
| `id` | Unique within the system (`epsilon_iii`). Rails and game code refer to bodies by it. |
| `parent_id` | The body it orbits. Empty for the root, the star, which sits at the zone's origin. Exactly one root. |
| `mass`, `mass_unit` | Stars in solar masses, planets in Earth or Jupiter masses, moons in kg. Stations and gates 0: no SOI, nothing can orbit them. |
| `radius_km` | Its size. |
| `orbit` | An `OrbitElements`; null only for the root. |
| `time_scale` | 1 is real time; 0 holds it where its elements put it at the epoch (planets, for now). |
| `pulls_ships` | Whether ships in its SOI feel its gravity. Off for the star while planets are fixed, or ships would fall sunward. |
| `reference_radius_km` | A station's own frame: within it, "stopped" means moving with the station. 0 for none. B5 has 300. |
| `tidal_lock` | Turns once per orbit so one face always looks at the parent: its -Z, longitude 0 of its map (a `BodyLook` whose map is centred elsewhere says so in `map_center_longitude_deg`; Io's is 180), with the orbit's normal as its axis (`Ephemeris.orientation_of`, drawn by `SystemSky`). Jupiter's four moons and Epsilon III's moon (owner 2026-12-12). Only the look turns, not physics: no body has a spin that ships feel. |
| `day_hours` | How long one turn about its own axis takes, in hours of game time, even when `time_scale` holds its orbit; negative turns westwards, 0 not at all. Looks only, and not with `tidal_lock`. Epsilon III 26 (owner 2026-12-24), Jupiter 9.925 (its real one). |
| `axial_tilt_degrees` | How far that axis leans from the system's up; rings lean with it. Not with `tidal_lock`. |

Orbit elements, astronomers' convention (ecliptic, Z up; the game turns them into Godot's Y up):

| Field | Meaning |
| --- | --- |
| `semi_major_axis`, `distance_unit` | AU round a star, km round a planet. |
| `eccentricity` | 0 is a circle; below 1 (no escape orbits on rails). |
| `inclination_deg`, `ascending_node_deg`, `argument_of_periapsis_deg` | The orbit's tilt and turn, in degrees. 0 for a flat orbit. |
| `mean_anomaly_deg` | Where on the orbit the body is at the epoch (tick 0). |

## Solid bodies

Planets, moons and stars (bodies with mass) are solid: `BodySurfaces` (`systems/body_surfaces.gd`, added by
`System` on every peer) gives each a sphere of its `radius_km`. One that orbits is kinematic and moved each
tick like a station's hull, so a ship touching a moon is pushed by it. Stations and gates (mass 0) get none:
their own hulls are what ships hit. Surfaces have a physics layer of their own that only ship bodies
scan, so bay areas and shape queries never find them. A capital ship whose hull is separate bodies (the
Hyperion) passes through them, as it does through stations. Hitting a surface does no damage, as hitting a
station does none. Shots are tested
against ships only, so they pass through bodies, and NPC pilots do not steer round them.

## Stations and gates on rails

A station or gate rides a body with an `OrbitRails` component (`ships/orbit_rails.gd`; Babylon 5 and the
jump gate have one, free by default). A scenario entry names the body in `rails_body`
(`ScenarioShip`); its `position` is then ignored and its `rotation_degrees` kept: it stays turned that way
in space as it orbits.

- Every machine places it each tick from `System.ephemeris` (no snapshots: `SpaceObject.on_rails`), as
  Babylon 5's rotation already runs on the clock. The server sends only the body's id, once, in the
  component's state.
- It is kinematic: Jolt moves it to each tick's place over the step, so ships hit a moving body.
  `Ship.motion_velocity` gives its body's velocity. So is its hull (`OrbitRails.hull_of`: B5's collision is
  StaticBody3Ds in its sections), placed with it each tick; left static, it jumped 37.6 m a tick and flung
  touching ships off at up to 1.35 km/s.
- Clients place it where they fly their own ship: the pilot's client predicts its ship k ticks ahead of its
  own tick (the server applies input N at its tick N + k; k is several ticks right after a launch and
  settles toward 0 as the input lead adapts). The server sends the tick each acked input was applied at
  with the pilot's state, and `PredictionClock` (`Galaxy.prediction_clock`) eases the client's rails to
  tick + k. Placed at its plain tick, B5 was k x 37.6 m from the pilot's ship (a ~409 m correction at
  launch in a 50 ms lag run).
- Anything a railed station carries moves with it each tick, not each frame: a frame can run several ticks,
  37.6 m each at B5. A cobra bay arm holds its ship per tick on the server and, on the pilot's client, its
  own still-frozen ship (`cobra_bay_arm.gd` `_on_tick`, `_station_after`). Held per frame there, the ship
  was a frame's ticks behind B5 when the release arrived: 71-145 m corrections; now about 6 m, as off a
  still Babylon 5.
- Every scenario now puts Babylon 5 and its gate on rails in Ran (`b5:ran_test`, which held only those, was
  removed on 2026-12-12; Testbox is the testing scenario). The playtest (`b5:sandbox`) moved to Ran once steps 3 and 4 were in (owner, 2026-12-06):
  free ships start beside B5 with `ScenarioShip.near_body` (`documentation/scenarios.md`), and its arena
  rules come from the scenario. `b5:test_system` was retired on 2026-12-07 (PvP is the arena now).

## Other ships, drawn relative to their body

A client draws other ships from snapshots about 100 ms plus the latency in the past (`SnapshotClock`),
but bodies on rails where it shows them now (`Galaxy.rails_tick`: its tick, or the pilot's predicted tick).
Babylon 5 moves 37.6 m a tick, so a fighter beside it was drawn 500-700 m behind it. Each drawn ship's
`FrameShift` (`ShipSnapshots.frame`) moves it by its reference body's motion from the snapshot moment to
the shown one (owner 2026-12-06):

- The body is `Ephemeris.reference_body_at` the ship: B5 within its 300 km frame, else the moon or planet
  whose SOI it is in. Leaving a body outward waits until 1.1 x its reach (no flicker at the edge), and a
  change of body blends the shift over 1 s (the two shifts differ by hundreds of metres).
- Other ships' shots are drawn the same way, relative to the body where they were fired
  (`Shot.drawn_position`, `Bolt`); our own predicted shots and ships are not shifted.
- The server's favour-the-shooter rewind moves a rewound target on with its body to the present
  (`ShotField._with_its_body`): the shooter saw it relative to the body as it is now.
- A jump vortex opened by a gate on rails moves with the gate (its `OrbitRails`). A ride into or out of a
  vortex (`EntryRide`, `VortexRide`) counts the server's ticks; the pilot's client reads it at
  `Ship.rides.tick_here` (its tick plus the prediction offset), as it reads rails, and `ShipReconciler` judges a
  ride's states by the server's own tick (`applied_at`). Hazards read a riding ship where it is at the
  tick's start (`Ship.rides.position_at_tick_start`), not where `ShipRides.follow` put it for the tick's end.
- Fog-of-war ghosts go with the body the contact moved with: the server names it (`FogOfWar.contact_data`
  "body": its rails body, else a ship's reference body), and the client keeps the ghost at its offset from
  that body, drifting at its last velocity relative to it, placed at `Galaxy.rails_tick`
  (`ContactLog.ghost_position`). A railed station's ghost rides its rails; a free object's stays put.
- NPC intercepts keep a sighting the same way (`Faction.contact_memory` and the INTERCEPT order: "body" and
  the offset from it, `ThreatAssessment.place_of`), and the pilot flies beside that body
  (`AiPilot.fly_to_beside`, issue 54).
- Not shifted yet: other things drawn at `Galaxy.shown_tick` in zone coordinates.

**Checked from two clients (2026-12-09, `tests/lag/frame_run.sh`, 50 ms one way).** Watcher (from EASS
Hyperion) and Mover (from B5) each watch the other; errors are from where the server has the ship or
shot, measured from the body it is drawn with:

| Case | Before the fix | After |
| --- | --- | --- |
| B5 node vs Ephemeris at `rails_tick` | 0 | 0 |
| Other ships' shots near B5 | 4 mm median, 14 mm max | same |
| Ships inside B5's frame (coasting, NPC patrols, Hyperion) | 37.6-41.7 m, steady | 0-0.11 m median, 0.2 m p95 |
| Mover flying a pattern beside B5 | 34-37.6 m | 4-40 mm median, 7-70 mm p95 |
| Mover outside the frame, with Epsilon III (`--fly-out`, ~5 km/s) | 118 m median | 0.9 m median, 1.4 m p95 |
| Mover's bolts as fired, from its drawn ship | 35.9 m median | 5.9 m (the muzzle: 5.2 m) |

The error was one tick of each ship's motion in the zone frame (at B5: its 37.6 m a tick). After the
physics step of tick N the world is at tick N+1 for rails (`OrbitRails.transform_after`) and for shots (a
gun fires at N from the pose before the step), but snapshots were sent stamped N (`Ship._after_tick_loop`:
`NetworkTime.tick - 1`), so `FrameShift` moved the ship by the body's motion from the wrong moment. The
server's hit test had the same offset (`System.after_step(N)` tested the shot's stretch to N against ships
at N+1, and kept their history as N): a shot between two ships flying together at B5's speed passed
37.7 m wide (`test_hits.gd`). Fixed (owner's go-ahead, 2026-12-09): snapshots are stamped
`NetworkTime.tick`, and `after_step` keeps history and tests hits at tick + 1. Favour-the-shooter is
unchanged: the client's view tick and the server's history moved together.

**Launch pop-in (fixed 2026-12-09).** A ship new on a client (a launch, a contact coming into range) was
drawn up to ~400 m off for its first ~8 ticks: until its first snapshot it sat at its spawn position in zone
coordinates (the spawn carries no tick) while B5 moved on, and then its first snapshot, stamped a few ticks
after the moment drawn, was shifted from that moment (188 m). Now `ShipSnapshots.draw` hides a ship new
here until its first snapshot is drawn (not one our player is aboard, nor one flown here), and `show` shifts
a sample from before the oldest snapshot from that snapshot's tick. After: first frames within 15 m.
What is left at a Hyperion launch is the server's: a fighter launched from EASS Hyperion sometimes starts
still in Ran's frame (without the carrier's 2.26 km/s) for a few ticks, or for good when two launches fall
in one tick (Watcher drifted 116 km in a minute); not fixed.

Also seen, smaller: the 1 s blend at the frame
edge moves Mover by up to ~600 m as designed; and a ship 35 km away riding into the gate's vortex is drawn
up to ~56 m off after the fix (interpolating sparse snapshots of a fast ride; 0.1° on screen).

## What "stopped" means (step 4)

Beside Babylon 5 a ship at rest in the zone's frame is doing 2.26 km/s past it. So each ship has a
reference body (`ShipReference`, `Ship.reference`), chosen each tick the way drawing chooses one
(`FrameShift.choose_body`: B5 within its 300 km frame, else the moon or planet whose SOI it is in, and
leaving outward waits until 1.1x that reach). `Ship.reference_velocity(tick)` is that body's velocity;
when the body changes it eases from the old one over `ShipReference.EASE_TICKS` (3 s), so flight assist
doesn't suddenly brake against a new body (owner 2026-12-06: hysteresis plus easing).

Jump gates have frames too, 100 km (owner 2026-12-12, after a Testbox playtest): Sol's gate orbits Io at
1.15 km/s, so a ship out of its exit, stopped relative to Io, was pushed away from the gate. A frame can
hold frames of bodies riding it: Ran's gate is its own body riding B5 50 km off (`CelestialBody.offset`), and
of the frames holding a point the nearest body's wins (`Ephemeris.reference_body_at`), so beside B5 it is
B5's though the gate's frame reaches past it. Still inside a frame's reach, a nearer body's frame takes
over at once; the 1.1x hysteresis is only for leaving outward. An exit ride already moves with its gate
(`VortexRide.drift`), so the ship comes out stopped in the gate's frame. Tests: `test_gate_frames.gd`.

- **Flight assist** (`HelmCapability._rollback_tick`, and replays through `Ship.replay_thrust` with the
  tick) brakes the velocity relative to it: autobreak beside B5 stops the fighter beside B5.
- **HUD speed** is relative and names the body: "SPEED: 12.0 m/s REL BABYLON 5" (`Ship.relative_velocity`,
  `Ship.reference_name`; the Starfury's centre UI and targeting HUD).
- **NPCs** hold still against their anchor's motion (`motion_velocity`: a body on rails is kinematic, so its
  `linear_velocity` reads zero), else against their own reference (`FlightAnchor.velocity`).
- **Jumps** carry the speed relative to the gate's body (`JumpEntrance.exit_speed`), not B5's orbit.
- Hyperion launches give fighters the carrier's `motion_velocity`; fog contacts carry it too.
- The reference is chosen on live ticks only; a replay uses the body chosen now, with its ease by tick.

## Light and bodies on screen (step 5)

Clients only; headless machines build none of it. `SystemSky` (`systems/system_sky.gd`, a node in
`systems/ran/ran.tscn`) does three things each frame, from the zone camera's eye (`ZoneView.eye_of`) at
the rails' time (`Galaxy.rails_tick`):

- **Sun light.** A DirectionalLight3D shining from the root body (the star) at the eye. Its energy drops by
  how much of the star's disc a body covers from the eye (`SystemSky.eclipse`, `covered`: overlap of the
  two apparent discs). Bodies under 100 km radius (stations) don't eclipse: their shadow darkens only
  what is near them, which shadow maps draw. Epsilon III sits at mean anomaly -150° round its star so a
  new world opens with B5 in sunlight, seeing the planet's day side; B5 passes through Epsilon III's
  shadow about 15 h in and the moon's about 19 h in.
- **Sun halo.** A glow round the true-size disc (0.37° from Ran), `sun_halo_degrees` in radius on screen,
  drawn with the star so bodies in front hide it; it fades to a faint corona in eclipse. Turned to the eye
  in GDScript: the material's billboard is single precision and drew it a degree off at Ran's coordinates.
- **The backdrop** (nebulae, reflections, no ambient) is `SpaceBackdrop`'s, which SystemSky extends; see
  below.
- **Bodies as impostors.** Each body in `body_scenes` (id -> a scene whose root is a mesh, any size) or
  `body_looks` (id -> a `BodyLook` resource: texture, atmosphere rim, night lights, drawn by
  `planet_body.gdshader`; used for planets and moons, `body_scenes` for the unshaded star) is
  drawn at its true direction, 100-200 km from the eye (`drawn_distance`: further for further bodies, by
  log of the true distance), scaled to its true angular size. Nearer than 100 km, where it is. At 500 km the
  depth buffer no longer kept the planet in front of the star or the star field, in a window; 200 km
  did. Ships further than a body's drawn distance, in front of it, are hidden by it. `ZoneView.MIN_FAR` is
  300 km.
- **Procedural bodies.** A `BodyLook` with `kind` ROCKY or GAS_GIANT and no `albedo_map` is baked on the
  client: `PlanetBaker` draws `planet_gen.gdshader` once into a SubViewport (2048x1024 by default) and keeps
  the image with mipmaps, then `planet_body.gdshader` draws it like any texture. Noise is by 3D direction,
  so no seam or pole pinching. Seed, palette, sea level, ice line, bands are fields on the look. Visuals
  only: nothing on headless machines, and clients may differ by float rounding.
- **Rings and tilt.** `BodyLook.ring_inner/ring_outer` (planet radii) add a flat quad on the body's equator
  (`planet_ring.gdshader`: annulus cut, 1D colour and see-through profile from `ring_texture` or the seed,
  mipmapped). The planet's shadow on the ring and the ring's shadow on the planet are worked out in the two
  shaders from the light direction (`light()` has no `VERTEX`: view-space position comes in as a varying), so
  `SystemSky` passes nothing. The tilt is the body's, not its look's: `CelestialBody.axial_tilt_degrees`.
- The star field (`addons/star_field/star.gdshader`) draws stars at the far end of the depth buffer, so
  bodies and ships hide them, and skips the system's own star (drawn as a body).
- Checked in a window with a throwaway scene saving screenshots; unit tests cover the maths
  (`test_system_sky.gd`).

## Background nebulae and the backdrop

`SpaceBackdrop` (`systems/space_backdrop.gd`) is the space behind everything, on clients: SystemSky in a
star system, or as it is on the title screen (owner 2026-12-06).

- **A nebula is a resource** (`Nebula`, `systems/nebula.gd`): a texture, the direction of its centre, roll,
  width in degrees (its height follows the picture unless set), energy, tint, edge fade, and its fill
  light's colour and energy. `systems/nebulae/epsilon_nebula.tres` is shared by Ran and the
  title screen. A backdrop lists up to 4 in `nebulae`.
- **Drawn by the sky shader** (`systems/space_sky.gdshader`): first, at infinity, from each pixel's
  direction, so nothing follows the camera and nothing depends on world coordinates. The picture lies on
  the sky by angle (azimuth across, elevation up), so a 360° nebula is a band all the way round; its
  edges fade. `Nebula.uv_at` is the same maths in GDScript, for tests: keep the two alike.
- **Stars blend with it.** `star.gdshader` adds its stars' light (it used to mix), so a star over a nebula
  brightens it instead of covering it, whichever draws first.
- **Turning the backdrop node turns its nebulae** and their light, to put a shared nebula in view of a
  scene's cameras (the title screen's looks along +X). `fill_scale` brightens the fill light in one scene
  (the title screen: 3.1, as it was).
- **Fill light:** the brightest nebula's `light_color` at `light_energy`, shining from it. None: space is
  realistic near black. No ambient light otherwise.
- **Reflections.** Metal reflects the nebulae and `reflection_sky` (Ran: its panorama), which is never drawn
  (the star field is the sky). Starfury hulls are fully metallic and stayed dark in full sun without it.
  Godot's specular occlusion scales reflections by the ambient light, so at ambient 0 metal reflects
  nothing: with anything to reflect comes a 3% ambient (`REFLECTION_AMBIENT`), which metal takes none of.

## Sol (owner 2026-12-09)

`b5:sol_system` (`systems/sol/sol_system.tscn`) with bodies in `b5:sol` (`systems/sol/sol.tres`): the Sun,
Jupiter, Io, and the Sol jump gate. Only these four so far.

- **Jupiter** is J2000 (a 5.2029 AU, e 0.0484, i 1.304 deg) and held at its epoch (`time_scale` 0), as
  Epsilon III is. Radius 69,911 km, one Jupiter mass.
- **Io** uses JPL Horizons' numbers (owner's choice): mean radius 1821.49 km, semi-major axis 422,000 km,
  e 0.00472, i 0.0375 deg, mass from GM 5959.9155 km^3/s^2 (8.93e22 kg). It runs in real time (period 1.77
  days). JPL's block gives no node, periapsis or mean anomaly, so those are 0. Not done: Io is tidally
  locked (its texture should turn with its orbit; bodies are not spun yet) and its inclination is to
  Jupiter's equator, which is not modelled.
- **The gate** is a body orbiting Io at 4,500 km (about 2.5 Io radii, inside Io's 8,000 km sphere of
  influence), on its own rails like Ran's. The distance is a placeholder: there is no canon figure, only a
  screenshot (Io filling the frame). The trade station (`io_station`) shares the orbit, 50 km from the gate towards Io, held there by an `offset` from the gate (2026-12-20). The sandbox scenario places
  "Sol Jump Gate" (Earth Alliance) on it.
- **Looks:** the Sun is an unshaded scene (`bodies/sun.tscn`), Jupiter and Io are `BodyLook`s
  (`jupiter_look.tres`, `io_look.tres`, the textures in `bodies/Jovian/`, imported VRAM-compressed with
  mipmaps). The star field is centred on Sol (`celestial_coords` 0).
- **At 5.2 AU** the zone's coordinates are about 7.8e11 m, four times Ran's: Jolt's single-precision
  broadphase spacing is about 65 km there (16 km at Ran). Shot hits already go through `HullProbe`, but
  area overlaps (docking, bays) at this distance are untested: `test_far_areas.gd` checks only Ran's.

## Proxima (owner 2026-12-24)

`b5:proxima` (`systems/proxima/proxima.tscn`) with bodies in `b5:proxima_centauri`
(`systems/proxima/proxima_centauri.tres`), in the Sandbox and Testbox. Tests: `tests/unit/test_proxima_system.gd`.

| Body | Orbit | Mass, radius | From |
| --- | --- | --- | --- |
| Proxima Centauri | - | 0.1221 suns, 112,700 km | Suárez Mascareño 2025 (arXiv 2507.21751); radius Anugu 2026 (2610.33373) |
| Proxima d | 0.02881 AU, 5.12 days | 0.26 Earths, 4,409 km | Suárez Mascareño 2025 |
| Proxima b | 0.04848 AU, 11.18 days | 1.055 Earths, 6,499 km | Suárez Mascareño 2025 |
| Proxima III | 0.07 AU, 19.4 days | 0.9 Earths, 6,200 km | fiction (Babylon 5; orbit and mass: owner) |
| Proxima c | 1.60 AU, 5.8 years | 5.2 Earths, 13,400 km | Kervella 2026, Gaia DR4 (2612.03619) |

- **What is measured**: the orbits and masses of d and b (the masses are minimums). Their radii are modelled from the mass, as
  nobody has seen them cross the star, and how d, b and c look is made up. Proxima III follows a still from the show (owner): dry, tan and brown with blue-grey patches. c is still disputed: a long-period signal is there, its orbit and mass are
  not settled, and its radius is a guess for a planet with much gas or ice.
- **Phases**: d and b stand as they did relative to each other on 25 September 2024, when b passed between its star and us. The others' are free
  choices. The planets are held (`time_scale` 0), as everywhere. c's 26 degree tilt is the difference between its measured inclination (73) and
  the one assumed for the others (47); the true angle could be larger.
- **d, b and III are tidally locked**, which is likely this near the star, but not measured.
- **Proxima Station and the gate** share a 20,000 km orbit of Proxima III (8.2 h), 300 km apart (owner). The gate rides the station at a fixed
  offset, as Babylon 5's does, so the two never drift. The station's frame is 450 km, so a ship "stopped" anywhere between them keeps up
  with both; with the usual 100 km each it would be left behind at 4.2 km/s in the middle. A cargo shuttle takes 20 minutes to cross.
- The gate is not at an L4 point, as some say of it: that of the planet and its star is 10.5 million km away, 6 days at 20 km/s.
- **Sky**: the star field is anchored on `Proxima Centauri`. Alpha Centauri's two stars, 0.2 light years off, are the brightest in it.

## Rules worth knowing

- **Time is the tick.** `System.seconds_at(tick)` is the Ephemeris clock: tick 0 is the epoch. Never sum
  frame times. Until saves exist, orbits restart when the server restarts.
- **A body's orbit uses only its parent's mass.** Bodies on the same orbit share its period, so a
  Lagrange point or a convoy is the same elements with another `mean_anomaly_deg`. (B5 was at the moon's L5;
  since 2026-12-12 it is on its own 22,000 km orbit, so it drifts from the moon.) Ran's `jump_gate` body
  rides B5 at a fixed offset (`CelestialBody.offset`, no orbit: 50 km along +X, away from the planet at
  tick 0, so the exit looks at B5 against Epsilon III around tick 0), and the Ran scenarios' gate rides it.
- **Gravity is patched conics.** A ship feels only the body whose SOI it is in, plus that body's own
  acceleration on its rails, so it keeps up with a moon. Keep stations outside moons' SOIs unless they are
  meant to orbit the moon.
  Ships fly with it (step 3): `Ship.forces.total` adds mass x `Ephemeris.gravity_at` to their thrust each
  tick, on the server and in the pilot's replays (at the predicted tick there, `PredictionClock`), so a
  fighter coasting beside Babylon 5 falls round Epsilon III with it (0.154 m/s² there). Stations on rails
  don't fly; a system without bodies has no gravity. Jolt's own gravity stays off.
- **The zone's frame is the star's.** Zone coordinates are the Ephemeris's: the star at the origin.
  Jolt's broadphase tests rays and shape casts in single precision, even in this double build: at Ran's
  1.58e11 m (16 km between floats) a ray that isn't axis-aligned can miss a ship it passes through
  (found 2026-12-06). Shot hits avoid it (owner's choice): each ship is tested alone in its own frame in
  a small space at the origin (`HullProbe`, `ShotField._hull_hit`), and so is an NPC's line of fire
  (`GunAim.line_clear` -> `ShotField.first_hull_along`, 2026-12-07). Area overlaps stay in the zone's
  space and hold there (2026-12-07, `test_far_areas.gd`): Jolt's broadphase only pairs bounds, and
  `AABox` rounds double bounds outward, so out here it pairs too much, never too little; as far as the
  tests show, the overlap test that follows is exact. Covered at B5's distance: docking, deck control's
  `_occupied` and the Hyperion's launch-bay check; a fighter in one Hyperion bay is not seen by its
  neighbours 30 m away; a fighter 60 m off B5's 2.8 m bay is not inside it; and a fighter docks with
  B5 while both move at 2.26 km/s on its rails. The escort sphere (`CommandCapability`) is not used
  yet; test it there when it is. A slanted ray or shape cast is what misses: keep those off the zone's
  space.
- **Ephemeris times cost.** A time not in its two-slot cache solves every body (about 8 µs in Ran). Per tick
  is fine; per shot and ship is not: the server's rewind moved each ship with its body for every shot and
  held the server at 1 frame a second under a player's fire, until each ship's rewound pose was kept for
  the tick (`ShotField._rewound_pair`).
- **Checking the numbers.** Speed of a circular orbit = √(G·M / r); B5 at 22,000 km round Epsilon III
  (0.421875 M⊕) does 2,765 m/s, one orbit per 13.89 h. The tests are the quickest place to try values.

## Immolan

Beta Hydri (`b5:beta_hydri`, zone `b5:immolan`, `star_name` "bayer:Bet Hyi"; owner, 2027-01-01), in the Sandbox
only. Claimed by the Centauri.

- **The star:** 1.107 solar masses, 1.831 solar radii, 3.45 solar luminosities
  ([Wikipedia](https://en.wikipedia.org/wiki/Beta_Hydri)). It is leaving the main sequence, so its habitable zone
  has moved out; about 1.7 to 3.1 AU today is our estimate.
- **Immolan V**, the one planet built: Earth's mass and radius at 2.1 AU (a year of 2.9), held on its orbit.
  Its look is made up.
- **Station and gate:** each has its own orbit 1,000 km up (105 minutes), the gate 1.94 degrees ahead: always
  250 km apart. Not a fixed `offset` as at Proxima, which would swing the gate between 750 and 1,250 km up. So
  the two differ by 250 m/s in the zone, and a ship between them takes the nearer one's frame (200 and 150 km).
- **The colony:** 84 million, tag `temple_to_gon`, which nothing reads yet (tourism comes later). It covers its
  own water, food and luxury foods (`unmodelled`), as Proxima III does.
- Tests: `test_immolan_system.gd`.
