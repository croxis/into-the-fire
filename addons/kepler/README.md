# Kepler

Celestial bodies on Keplerian rails, for Godot 4 (built for a `precision=double` engine; `float` and
`Vector3` are then 64-bit). Pure GDScript, no nodes and no rendering, so a headless server can use it.
Written for Into The Fire but free of its code.

- `Kepler`: the maths (Kepler's equation, state vectors, periods, SOI radius, units). Elements use the
  astronomers' convention (ecliptic, Z up, degrees); results are in Godot's frame (Y up), metres, m/s.
- `OrbitElements`: one orbit's six elements, as authored. Semi-major axis in AU, km or m.
- `CelestialBody`: a body's mass (kg, or solar, Earth or Jupiter masses), radius, parent, orbit,
  `time_scale` (0 holds it at its epoch position), `pulls_ships` and `reference_radius_km` (a station's
  own frame for "stopped").
- `CelestialSystem`: a system's bodies as a resource; `validate()` lists problems.
- `Ephemeris`: positions, velocities and rails accelerations by time, in the system's frame (origin at the
  root star); `soi_body_at`, `reference_body_at` and `reference_velocity_at` ("stopped" = moving with the
  SOI body, or with a station inside its reference frame) and
  `gravity_at` (the SOI body's pull plus its rails acceleration, so ships keep up with it).

Rules:

- Time is seconds since the system's epoch, from a tick count, never summed frame times: every peer then
  computes the same positions and nothing is synced.
- A body's orbit uses only its parent's G·M, so bodies sharing an orbit share its period: a Lagrange
  point is the same elements with the mean anomaly shifted by ±60°.
- G·M constants are the IAU nominal values; masses in solar, Earth or Jupiter masses never go through G.

Tests: `tests/unit/test_kepler.gd`, `tests/unit/test_ephemeris.gd` (Epsilon III, its moon and Babylon 5).
