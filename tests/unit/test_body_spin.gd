extends GutTest
## CelestialBody.day_hours and axial_tilt_degrees: a body turns about its own tilted axis
## (issue 6; owner 2026-12-24: Epsilon III's day is 26 hours). Ephemeris.orientation_of gives
## the turn, SystemSky draws it. Only looks turn: ships don't feel it.

const HOUR := 3600.0


## A star and one planet held at its epoch, with a [param day] hour day and [param tilt].
func _ephemeris(day: float, tilt := 0.0) -> Ephemeris:
	var star := CelestialBody.new()
	star.id = &"star"
	star.mass = 1.0
	star.mass_unit = Kepler.MassUnit.SOLAR
	var planet := CelestialBody.new()
	planet.id = &"planet"
	planet.parent_id = &"star"
	planet.radius_km = 5000.0
	planet.orbit = OrbitElements.new()
	planet.orbit.semi_major_axis = 1.0
	planet.time_scale = 0.0
	planet.day_hours = day
	planet.axial_tilt_degrees = tilt
	var system := CelestialSystem.new()
	system.bodies = [star, planet] as Array[CelestialBody]
	return Ephemeris.new(system)


func test_a_body_without_a_day_does_not_turn() -> void:
	assert_eq(CelestialBody.new().day_hours, 0.0)
	assert_eq(_ephemeris(0.0).orientation_of(&"planet", 12345.0), Basis.IDENTITY)


func test_it_turns_once_a_day_eastwards() -> void:
	var e := _ephemeris(20.0)
	assert_almost_eq(e.orientation_of(&"planet", 0.0).z, Vector3.BACK, Vector3.ONE * 1e-9)
	# Counter-clockwise seen from the north (+Y): +Z goes to +X in a quarter day.
	assert_almost_eq(e.orientation_of(&"planet", 5.0 * HOUR).z, Vector3.RIGHT, Vector3.ONE * 1e-9)
	assert_almost_eq(e.orientation_of(&"planet", 10.0 * HOUR).z, Vector3.FORWARD, Vector3.ONE * 1e-9)
	assert_almost_eq(e.orientation_of(&"planet", 20.0 * HOUR).z, Vector3.BACK, Vector3.ONE * 1e-9)


func test_a_negative_day_turns_the_other_way() -> void:
	assert_almost_eq(_ephemeris(-20.0).orientation_of(&"planet", 5.0 * HOUR).z, Vector3.LEFT, Vector3.ONE * 1e-9)


func test_a_tilted_body_turns_about_its_own_axis_without_wobbling() -> void:
	var e := _ephemeris(20.0, 30.0)
	var axis := Vector3.UP.rotated(Vector3.BACK, deg_to_rad(30.0))
	for step in 8:
		var basis := e.orientation_of(&"planet", step * 2.5 * HOUR)
		assert_almost_eq(basis.y, axis, Vector3.ONE * 1e-9, "its axis stays put at step %d" % step)
		assert_true(basis.is_orthonormal())
	assert_almost_eq(e.orientation_of(&"planet", 0.0).x.angle_to(e.orientation_of(&"planet", 5.0 * HOUR).x),
			PI / 2.0, 1e-9, "a quarter turn in a quarter day")


func test_a_body_leans_even_if_it_does_not_turn() -> void:
	assert_almost_eq(_ephemeris(0.0, 30.0).orientation_of(&"planet", 99.0).y,
			Vector3.UP.rotated(Vector3.BACK, deg_to_rad(30.0)), Vector3.ONE * 1e-9)


func test_a_locked_body_cannot_also_have_a_day_or_a_tilt() -> void:
	var system := _ephemeris(20.0).system
	assert_eq(system.validate().size(), 0)
	system.find(&"planet").tidal_lock = true
	assert_eq(system.validate().size(), 1, "a day")
	system.find(&"planet").day_hours = 0.0
	system.find(&"planet").axial_tilt_degrees = 5.0
	assert_eq(system.validate().size(), 1, "a tilt")


func test_epsilon_iii_and_jupiter_have_their_days() -> void:
	var ran := load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem
	var sol := load(Content.path_of(&"b5:sol")) as CelestialSystem
	assert_eq(ran.find(&"epsilon_iii").day_hours, 26.0)
	assert_almost_eq(sol.find(&"jupiter").day_hours, 9.925, 0.001)
	assert_eq(ran.validate().size() + sol.validate().size(), 0)


func test_the_sky_draws_the_turn() -> void:
	var system := Content.instantiate(&"b5:sol_system") as System
	add_child_autofree(system)
	var sky := system.get_node("SystemSky") as SystemSky
	sky.build()
	var e := system.ephemeris
	for t: float in [0.0, 2.0 * HOUR]:
		sky.update(e, e.position_of(&"io", t), t)
		var drawn := (sky.get_node("jupiter") as Node3D).global_basis.orthonormalized()
		assert_almost_eq(drawn.z, Vector3.BACK.rotated(Vector3.UP, TAU * t / (e.system.find(&"jupiter").day_hours * HOUR)),
				Vector3.ONE * 1e-6, "at %d s" % t)
