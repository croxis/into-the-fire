# systems/hyperspace/

Loaded when working here. Project-wide rules are in the top-level `CLAUDE.md`; the zone itself and zone
transfer are in `zones/CLAUDE.md`.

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
  (`HyperspaceStyle.Quality`, default MEDIUM), `graphics/reduce_flashes` (shared name: other flashing effects
  should read it too). The menu calls `refresh` on the `hyperspace_visual` group, which swaps the style or calls
  its `apply_settings`. Classic: LOW 3 noise layers and no flash light (sky/ambient/fog only); MEDIUM 5 and the
  light; HIGH 6 and `NearClouds`.
- `NearClouds` (HIGH): 160 billboards in a 4 km cube that follows the camera; the shader wraps each into the
  cube using `wrap_offset` (camera minus drift, mod the cube, worked out in doubles), so precision holds far
  from the origin. Not fogged (fog paints them the sky's colour and hides them); they fade by distance
  themselves, darker than the sky. `drift` is the currents hook. Headless renderers keep no MultiMesh
  custom data, so the per-cloud data is also in `clouds` for tests.
- Editor gotcha: saving a scene whose script the editor hasn't rescanned drops its exports (`title`); check
  the `.tscn` after saving.
- Cloud motion is `drift_velocity * TIME + drift_offset`; `drift_offset` is the hook for currents (not built).
- Visual only. Sensor range in hyperspace is gameplay (owner wants it reduced; not built here).
