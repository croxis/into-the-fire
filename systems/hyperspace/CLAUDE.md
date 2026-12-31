# systems/hyperspace/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`; the zone itself and zone
transfer are in `zones/CLAUDE.md`.

## Flying there (slice 2, owner 2026-12-13)

Zone properties on `System`, set in `hyperspace.tscn`, so normal space is untouched
(`test_hyperspace_flight.gd`):

- In a beacon's 30 km halo (owner 2026-12-28) flying is as in normal space: autobreak, velocity shown, no current. Ask
  `System.autobreak_works_at(place)` and `velocity_shown_at(place)`, never the two flags; a replay passes the place it replays.
- `autobreak_works` false: `HelmCapability.assist` skips autobreak and flip and burn, live and in prediction
  replays (both call it), and the toggle does nothing. The pilot's setting waits and comes back with the ship
  (`ZoneTransfer`). Autospin works. A ship whose pilot disconnects drifts on.
- `velocity_shown` false: no velocity bars, no Autobreak line. The Starfury's speed line stays away in halos too: no room.
- `speed_limit` 1.5 km/s (owner 2026-12-14, was 2), through the medium (relative to the current): `Ship.forces.medium`, part of
  `Ship.forces.total`, so replays keep it too; `JumpEntrance` brings faster ships in at it. Thrust across the
  motion still turns it.
- `lost_after_seconds` 60 (owner 2026-12-28): a ship that detects no beacon or ship for that long is destroyed with its
  cargo (`LostInHyperspace`). An NPC sent off the beams alone dies: keep it in a beam's signal or set `Ship.never_lost`.
- `currents_rms` 60 m/s: `HyperspaceCurrents`, a pure function of place, server time (`Ship.seconds_for`) and
  `WorldState.world_seed` (in the world snapshot). `Ship.forces.medium` adds each tick's change in it to the ship's
  velocity, live and in replays. None in a halo, full from 40 km (`System.calm_at`). A client knows only
  beacons its side detects, so it remembers those it lost (`System._beacons`). `test_hyperspace_currents.gd`.

Following a beam: the server measures each ship's signal (`TachyonBeams.signal_at`: 1 in the middle, 0.9 at
300 m, 0.5 at 900 m, none past 3 km, or 30 in a halo narrowing to 3 at 50 km) ten times a second (`BeamSense`, `Ship.beam`) and sends it, with the way to the
beam's middle, to that ship's pilot only. Never send clients the beams themselves (fog of war), but for the
chart of what their faction has explored: `NavCharts` (`Galaxy.charts`), `documentation/star_map.md`. `BeamCue` (in
`targeting_hud.tscn`, set on the Starfury's glass by `use_glass`) draws it: a circle straight ahead, an arrow below 90%.
`BeamRings`, beside it, rings where each beam leaves the halo the ship is in, from the joined beacons' IDs sent along.
The Starfury's cockpit adds a TACHYON percent line in the speed line's place (`center_ui.gd`), and the helm HUD of
other ships (`HelmHud`) one too.

Places are the star catalogue's times 30 km a light year (10 in Testbox; `StarPlaces`; `documentation/scenarios.md`, Routes).

## How hyperspace looks (client-only)

The zone scene draws nothing of its own (no WorldEnvironment), so a headless server loads no visuals.
`HyperspaceVisual` (a node in `hyperspace.tscn`) makes the player's chosen `HyperspaceStyle` on machines
that draw (`DisplayServer.get_name() != "headless"`), like `VortexVisual` does for vortices. Styles are content
(`[hyperspace_style]` in `content/babylon5.cfg`); the choice is `graphics/hyperspace_style` in PlayerConfig,
falling back to `b5:hyperspace_classic`. Owner 2026-12-05: classic B5 now, a "modern" style later.

- A style holds everything it draws, its own WorldEnvironment included.
- The zone is thousands of km across: never fill it. Clouds are a sky shader (drawn at infinity), low
  visibility is depth fog (by distance from the camera), and anything placed in space must follow the camera.
- Classic (reference: owner's video, `~/Videos/hyperspace.mp4`): `styles/classic/classic_clouds.gdshader`, 3D
  value-noise fbm on the view direction; `octaves` is the quality knob, the radiance cubemap uses
  `cubemap_octaves` (`AT_CUBEMAP_PASS`). Fog: depth 200 m to 3 km, ships hidden by eye at 3 km (owner).
  Aerial perspective 0.7 lets far ships fade into the clouds behind them; it needs the sky's realtime
  radiance (`Sky.process_mode` realtime), which is what makes a TIME-animated sky affordable.
- Flashes: `HyperspaceFlashes` (pure timing, seeded in tests) says when; `ClassicHyperspace` draws them on the
  sky (`flash`, squared because the sky mixes in linear light; `dim`), ambient and fog energy, and a
  shadowless `FlashLight` (DirectionalLight3D) that lights ships from the flash's direction. Never 3 flashes
  in a second (photosensitivity). `graphics/reduce_flashes` (owner): peaks 0.3, rising over 0.3 s, shallow
  dark spells. Each instance duplicates its Environment, since it changes it every frame.
- Settings (options menu, open during play): `graphics/hyperspace_style`, `graphics/hyperspace_quality`
  (`HyperspaceStyle.Quality`, default MEDIUM), `graphics/reduce_flashes` (`FlashSettings`, shared by every
  flashing effect: gate flares and washout dimmed, the cockpit flash dark). The menu calls `refresh` on the `hyperspace_visual` group, which swaps the style or calls
  its `apply_settings`. Classic: LOW 3 noise layers and no flash light (sky/ambient/fog only); MEDIUM 5 and the
  light; HIGH 6 and `NearClouds`.
- `NearClouds` (HIGH): 160 billboards in a 4 km cube that follows the camera; the shader wraps each into the
  cube using `wrap_offset` (camera minus drift, mod the cube, worked out in doubles), so precision holds far
  from the origin. Not fogged (fog paints them the sky's colour and hides them); they fade by distance
  themselves, darker than the sky. They move with the current (`carry`). Headless renderers keep no MultiMesh
  custom data, so the per-cloud data is also in `clouds` for tests.
- Editor gotcha: saving a scene whose script the editor hasn't rescanned drops its exports (`title`); check
  the `.tscn` after saving.
- The background never holds still (owner, 2026-12-05, from the video): the field drifts (`drift_velocity`),
  boils (a domain warp that evolves: `boil_speed`, `boil_amount`; too much warp smears clouds into streaks) and
  its large dark regions sweep (`region_velocity`). Tuned by mean frame-to-frame change against the video
  (ours ~1.2, the video's calm shots 1.5-3, in 64x36 grey per 24 fps frame). `drift_offset` is the hook for
  currents (not built). Keep tunables in the shader, not as overrides in the style `.tscn`.
- Visual only. Reduced sensor range is gameplay: the zone's `sensor_medium` (`network/CLAUDE.md`).
