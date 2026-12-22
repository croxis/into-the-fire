extends GutTest
## CelestialBody.tidal_lock: the body turns once per orbit, so one face (its -Z, longitude 0 of
## its map) always looks at its parent. Ephemeris.orientation_of gives the turn, SystemSky
## draws it. Io (owner 2026-12-12) and Epsilon III's moon are locked.

const DAY := 86400.0


## A planet with one moon on a 400,000 km orbit; [param locked] sets the moon's tidal_lock,
## [param time_scale] its clock (0 holds it at its epoch).
func _system(locked: bool, time_scale := 1.0) -> CelestialSystem:
	var planet := CelestialBody.new()
	planet.id = &"planet"
	planet.parent_id = &""
	planet.mass = 1.0
	planet.mass_unit = Kepler.MassUnit.SOLAR
	var orbit := OrbitElements.new()
	orbit.semi_major_axis = 400000.0
	orbit.distance_unit = Kepler.DistanceUnit.KILOMETRES
	orbit.eccentricity = 0.0
	orbit.inclination_deg = 20.0
	orbit.ascending_node_deg = 30.0
	orbit.mean_anomaly_deg = 40.0
	var moon := CelestialBody.new()
	moon.id = &"moon"
	moon.parent_id = &"planet"
	moon.radius_km = 1000.0
	moon.orbit = orbit
	moon.time_scale = time_scale
	moon.tidal_lock = locked
	var system := CelestialSystem.new()
	system.bodies = [planet, moon] as Array[CelestialBody]
	return system


func test_a_body_is_not_locked_unless_asked() -> void:
	assert_false(CelestialBody.new().tidal_lock)
	assert_eq(Ephemeris.new(_system(false)).orientation_of(&"moon", 12345.0), Basis.IDENTITY)


func test_the_root_body_has_no_orientation_to_give() -> void:
	assert_eq(Ephemeris.new(_system(true)).orientation_of(&"planet", 0.0), Basis.IDENTITY)


func test_a_locked_moons_minus_z_faces_its_parent_all_orbit_long() -> void:
	var e := Ephemeris.new(_system(true))
	var period := e.period_of(&"moon")
	for step in 8:
		var t := period * step / 8.0 + 100.0
		var basis := e.orientation_of(&"moon", t)
		var to_parent := (e.position_of(&"planet", t) - e.position_of(&"moon", t)).normalized()
		assert_almost_eq(-basis.z, to_parent, Vector3.ONE * 1e-6, "faces the planet at step %d" % step)
		assert_true(basis.is_orthonormal(), "a proper rotation at step %d" % step)


func test_its_axis_is_the_orbit_normal_so_it_turns_once_per_orbit() -> void:
	var e := Ephemeris.new(_system(true))
	var t := 5000.0
	var offset := e.position_of(&"moon", t) - e.position_of(&"planet", t)
	var normal := offset.cross(e.velocity_of(&"moon", t)).normalized()
	assert_almost_eq(e.orientation_of(&"moon", t).y, normal, Vector3.ONE * 1e-6)
	# A quarter orbit later it has turned a quarter turn about that axis (circular orbit).
	var quarter := e.period_of(&"moon") / 4.0
	var turned := e.orientation_of(&"moon", t).z.angle_to(e.orientation_of(&"moon", t + quarter).z)
	assert_almost_eq(turned, PI / 2.0, 1e-4)
	assert_almost_eq(e.orientation_of(&"moon", t).z, e.orientation_of(&"moon", t + 4.0 * quarter).z,
			Vector3.ONE * 1e-6, "back after one orbit")


func test_a_held_locked_body_still_faces_its_parent_with_a_proper_axis() -> void:
	var e := Ephemeris.new(_system(true, 0.0))
	var basis := e.orientation_of(&"moon", 9.0e6)
	var to_parent := (e.position_of(&"planet", 9.0e6) - e.position_of(&"moon", 9.0e6)).normalized()
	assert_almost_eq(-basis.z, to_parent, Vector3.ONE * 1e-6)
	assert_true(basis.is_orthonormal())
	assert_eq(basis, e.orientation_of(&"moon", 0.0), "held: it does not turn")


func test_jupiters_moons_and_epsilon_iiis_moon_are_locked_and_the_rest_are_not() -> void:
	var sol := load(Content.path_of(&"b5:sol")) as CelestialSystem
	var ran := load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem
	var locked := [&"io", &"europa", &"ganymede", &"callisto", &"epsilon_iii_moon"]
	for id: StringName in locked:
		var body := sol.find(id) if sol.find(id) else ran.find(id)
		assert_true(body.tidal_lock, "%s is locked" % id)
	for body in sol.bodies + ran.bodies:
		if body.id not in locked:
			assert_false(body.tidal_lock, "%s spins as it is" % body.id)


func test_the_sky_turns_a_locked_body_to_its_parent() -> void:
	var system := Content.instantiate(&"b5:sol_system") as System
	add_child_autofree(system)
	var sky := system.get_node("SystemSky") as SystemSky
	sky.build()
	var e := system.ephemeris
	var t := 3.0 * DAY
	sky.update(e, e.position_of(&"io", t) + Vector3(0, 0, 50000), t)
	var holder := sky.get_node("io") as Node3D
	var to_jupiter := (e.position_of(&"jupiter", t) - e.position_of(&"io", t)).normalized()
	assert_almost_eq(-holder.global_basis.orthonormalized().z, to_jupiter, Vector3.ONE * 1e-6)
	# Jupiter spins as it is: no lock, no turn.
	assert_eq((sky.get_node("jupiter") as Node3D).global_basis.orthonormalized(), Basis.IDENTITY)
