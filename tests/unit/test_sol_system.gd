extends GutTest
## Sol as content (b5:sol, a CelestialSystem; its zone is b5:sol_system): the Sun, Jupiter
## (J2000 elements, held at its epoch like Epsilon III) and Io, with the Sol jump gate in
## orbit round Io. Io's numbers are JPL Horizons' (owner 2026-12-09): radius 1821.49 km,
## semi-major axis 422,000 km, GM 5959.9155 km^3/s^2. The gate's 4,500 km orbit is a
## placeholder: no canon distance, only a screenshot with Io filling the frame.

const DAY := 86400.0

var bodies: CelestialSystem
var ephemeris: Ephemeris


func before_each() -> void:
	bodies = load(Content.path_of(&"b5:sol")) as CelestialSystem
	ephemeris = Ephemeris.new(bodies)


func test_sol_is_a_valid_celestial_system() -> void:
	assert_not_null(bodies)
	assert_eq(bodies.validate(), PackedStringArray())
	for id in [&"sun", &"jupiter", &"io", &"jump_gate"]:
		assert_not_null(bodies.find(id), id)


func test_jupiter_is_about_5_2_au_from_the_sun_and_held_at_its_epoch() -> void:
	var start := ephemeris.position_of(&"jupiter", 0.0)
	# J2000: a = 5.2029 AU, e = 0.0484, so between 4.95 and 5.46 AU.
	assert_between(start.length() / Kepler.AU, 4.95, 5.46)
	assert_eq(ephemeris.position_of(&"jupiter", 1.0e8), start, "held, as Epsilon III is")


func test_io_orbits_jupiter_at_422000_km_in_1_77_days() -> void:
	assert_almost_eq(bodies.find(&"io").radius_km, 1821.49, 1e-6)
	var jupiter := ephemeris.position_of(&"jupiter", 0.0)
	var distance := ephemeris.position_of(&"io", 0.0).distance_to(jupiter)
	# Eccentricity 0.00472: within 0.5% of the semi-major axis.
	assert_almost_eq(distance, 422000.0e3, 422000.0e3 * 0.005)
	assert_almost_eq(ephemeris.period_of(&"io") / DAY, 1.77, 0.02)


func test_io_moves_while_jupiter_stays() -> void:
	var t := 0.5 * DAY
	assert_eq(ephemeris.position_of(&"jupiter", t), ephemeris.position_of(&"jupiter", 0.0))
	assert_gt(ephemeris.position_of(&"io", t).distance_to(ephemeris.position_of(&"io", 0.0)), 1.0e6)


func test_the_gate_orbits_io_at_4500_km_inside_ios_sphere_of_influence() -> void:
	var gate := ephemeris.position_of(&"jump_gate", 0.0)
	var io := ephemeris.position_of(&"io", 0.0)
	assert_almost_eq(gate.distance_to(io), 4500.0e3, 1.0)
	assert_gt(ephemeris.soi_radius_of(&"io"), 4500.0e3)
	assert_eq(ephemeris.soi_body_at(gate, 0.0), &"io", "ships there feel Io's gravity")


func test_the_sun_does_not_pull_ships() -> void:
	assert_false(bodies.find(&"sun").pulls_ships)


func test_the_sol_zone_is_registered_and_draws_the_sun_jupiter_and_io() -> void:
	var system := Content.instantiate(&"b5:sol_system") as System
	add_child_autofree(system)
	assert_not_null(system.ephemeris)
	var sky := system.get_node("SystemSky") as SystemSky
	assert_true(sky.body_scenes.has(&"sun"))
	assert_true(sky.body_looks.has(&"jupiter"))
	assert_true(sky.body_looks.has(&"io"))


func test_the_gate_starts_where_io_is_well_lit_from_it() -> void:
	# From the gate, Io's lit share (the Sun's direction against the gate's, seen from Io) is
	# over half: the orbit's phase was chosen for a good look (M0 -90 deg), not from canon.
	var io := ephemeris.position_of(&"io", 0.0)
	var to_gate := (ephemeris.position_of(&"jump_gate", 0.0) - io).normalized()
	var to_sun := (ephemeris.position_of(&"sun", 0.0) - io).normalized()
	assert_gt(0.5 * (1.0 + to_gate.dot(to_sun)), 0.7)
