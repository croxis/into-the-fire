extends GutTest
## Ephemeris (addons/kepler): a whole system's bodies on rails, answered by
## time. Uses Ran as designed 2026-12-06: Epsilon III fixed, its Luna-ratio
## moon at 33,000 km, Babylon 5 at the moon's L5 (same orbit, 60° behind).

const HOUR := 3600.0

var system: CelestialSystem
var ephemeris: Ephemeris


func _body(id: StringName, parent: StringName, mass: float, unit: Kepler.MassUnit,
		radius_km: float, orbit: OrbitElements = null, time_scale := 1.0) -> CelestialBody:
	var b := CelestialBody.new()
	b.id = id
	b.parent_id = parent
	b.mass = mass
	b.mass_unit = unit
	b.radius_km = radius_km
	b.orbit = orbit
	b.time_scale = time_scale
	return b


func _orbit(a: float, unit: Kepler.DistanceUnit, m0_deg := 0.0) -> OrbitElements:
	var o := OrbitElements.new()
	o.semi_major_axis = a
	o.distance_unit = unit
	o.mean_anomaly_deg = m0_deg
	return o


func before_each() -> void:
	system = CelestialSystem.new()
	var star := _body(&"epsilon_eridani", &"", 0.82, Kepler.MassUnit.SOLAR, 516000.0)
	star.pulls_ships = false  # Planets are fixed, so the star's pull is off too.
	system.bodies.append(star)
	system.bodies.append(_body(&"epsilon_iii", &"epsilon_eridani", 0.421875,
			Kepler.MassUnit.EARTH, 4778.0, _orbit(1.058, Kepler.DistanceUnit.AU, 40.0), 0.0))
	system.bodies.append(_body(&"moon", &"epsilon_iii", 3.138e22,
			Kepler.MassUnit.KILOGRAMS, 1308.0, _orbit(33000.0, Kepler.DistanceUnit.KILOMETRES, 100.0)))
	var station := _body(&"babylon_5", &"epsilon_iii", 0.0,
			Kepler.MassUnit.KILOGRAMS, 4.0, _orbit(33000.0, Kepler.DistanceUnit.KILOMETRES, 40.0))
	station.reference_radius_km = 300.0  # Owner 2026-12-06.
	system.bodies.append(station)
	ephemeris = Ephemeris.new(system)


func test_a_fixed_planet_stays_where_its_elements_put_it() -> void:
	var start := ephemeris.position_of(&"epsilon_iii", 0.0)
	assert_almost_eq(start.length(), 1.058 * Kepler.AU, 1.0)
	assert_eq(ephemeris.position_of(&"epsilon_iii", 1.0e7), start)
	assert_eq(ephemeris.velocity_of(&"epsilon_iii", 1.0e7), Vector3.ZERO)


func test_babylon_5_orbits_at_2257_metres_a_second_every_25_and_a_half_hours() -> void:
	assert_almost_eq(ephemeris.velocity_of(&"babylon_5", 0.0).length(), 2257.3, 0.5)
	assert_almost_eq(ephemeris.period_of(&"babylon_5") / HOUR, 25.51, 0.01)


func test_babylon_5_stays_60_degrees_behind_the_moon() -> void:
	for t in [0.0, 5 * HOUR, 30 * 24 * HOUR, 3.0e8]:
		var planet := ephemeris.position_of(&"epsilon_iii", t)
		var moon := ephemeris.position_of(&"moon", t) - planet
		var station := ephemeris.position_of(&"babylon_5", t) - planet
		assert_almost_eq(rad_to_deg(station.angle_to(moon)), 60.0, 1e-6, "t=%s" % t)
		assert_gt(station.cross(moon).y, 0.0, "the moon leads (t=%s)" % t)


func test_a_moons_position_and_velocity_add_up_its_chain() -> void:
	var t := 7 * HOUR
	var moon_orbit: OrbitElements = system.find(&"moon").orbit
	var local := Kepler.state_at(moon_orbit, Kepler.gm(0.421875, Kepler.MassUnit.EARTH), t)
	assert_eq(ephemeris.position_of(&"moon", t), ephemeris.position_of(&"epsilon_iii", t) + local.position)
	assert_eq(ephemeris.velocity_of(&"moon", t), local.velocity)  # The planet is fixed.


func test_soi_is_the_innermost_body_whose_sphere_holds_the_point() -> void:
	var t := 2 * HOUR
	var moon := ephemeris.position_of(&"moon", t)
	var station := ephemeris.position_of(&"babylon_5", t)
	assert_almost_eq(ephemeris.soi_radius_of(&"moon") / 1000.0, 5710.0, 5.0)
	assert_eq(ephemeris.soi_body_at(moon + Vector3(3.0e6, 0, 0), t), &"moon")
	assert_eq(ephemeris.soi_body_at(station + Vector3(100, 0, 0), t), &"epsilon_iii",
			"B5 is massless and outside the moon's SOI")
	assert_eq(ephemeris.soi_body_at(Vector3(1.0e10, 0, 0), t), &"epsilon_eridani")


func test_stopped_means_moving_with_the_soi_body() -> void:
	var t := 3 * HOUR
	var moon := ephemeris.position_of(&"moon", t)
	assert_eq(ephemeris.reference_velocity_at(moon + Vector3(0, 1.0e6, 0), t),
			ephemeris.velocity_of(&"moon", t))
	var far_from_b5 := ephemeris.position_of(&"babylon_5", t) + Vector3(0, 400000, 0)
	assert_eq(ephemeris.reference_body_at(far_from_b5, t), &"epsilon_iii")
	assert_eq(ephemeris.reference_velocity_at(far_from_b5, t), Vector3.ZERO,
			"400 km from B5 it is the fixed planet's frame")


func test_near_a_station_stopped_means_moving_with_the_station() -> void:
	var t := 3 * HOUR
	var beside := ephemeris.position_of(&"babylon_5", t) + Vector3(0, 0, 50000)
	assert_eq(ephemeris.reference_body_at(beside, t), &"babylon_5")
	assert_eq(ephemeris.reference_velocity_at(beside, t), ephemeris.velocity_of(&"babylon_5", t))
	assert_eq(ephemeris.soi_body_at(beside, t), &"epsilon_iii", "the station's frame doesn't change gravity")


func test_a_station_frame_inside_a_moons_soi_is_found_too() -> void:
	var depot := _body(&"depot", &"moon", 0.0, Kepler.MassUnit.KILOGRAMS, 0.1,
			_orbit(3000.0, Kepler.DistanceUnit.KILOMETRES))
	depot.reference_radius_km = 20.0
	system.bodies.append(depot)
	ephemeris = Ephemeris.new(system)
	var t := HOUR
	var beside := ephemeris.position_of(&"depot", t) + Vector3(1000, 0, 0)
	assert_eq(ephemeris.reference_body_at(beside, t), &"depot")
	assert_eq(ephemeris.reference_velocity_at(beside, t), ephemeris.velocity_of(&"depot", t))


func test_inside_a_moons_soi_ships_feel_the_moon_and_move_with_it() -> void:
	var t := 4 * HOUR
	var moon := ephemeris.position_of(&"moon", t)
	var offset := Vector3(0, 0, 2.0e6)
	var gm_moon := Kepler.gm(3.138e22, Kepler.MassUnit.KILOGRAMS)
	var pull := -offset.normalized() * gm_moon / offset.length_squared()
	var expected := pull + ephemeris.acceleration_of(&"moon", t)
	assert_almost_eq((ephemeris.gravity_at(moon + offset, t) - expected).length(), 0.0, 1e-12)
	assert_almost_eq(ephemeris.acceleration_of(&"moon", t).length(), 0.1544, 1e-4,
			"the moon curves round the planet at 0.154 m/s²")


func test_the_star_pulls_nobody_when_switched_off() -> void:
	assert_eq(ephemeris.gravity_at(Vector3(1.0e10, 0, 0), 0.0), Vector3.ZERO)


func test_a_ship_parked_beside_babylon_5_stays_beside_it() -> void:
	# Fly a free ship for 10 minutes at 60 Hz the way FlightIntegrator will
	# (semi-implicit Euler), starting 100 m from B5 with B5's velocity.
	var dt := 1.0 / 60.0
	var pos := ephemeris.position_of(&"babylon_5", 0.0) + Vector3(100, 0, 0)
	var vel := ephemeris.velocity_of(&"babylon_5", 0.0)
	for tick in 36000:
		var t := tick * dt
		vel += ephemeris.gravity_at(pos, t) * dt
		pos += vel * dt
	var station := ephemeris.position_of(&"babylon_5", 36000 * dt)
	assert_almost_eq(pos.distance_to(station), 100.0, 2.0,
			"without gravity it would have drifted about 2.8 km")


func test_validate_reports_broken_systems() -> void:
	var broken := CelestialSystem.new()
	broken.bodies.append(_body(&"a", &"", 1, Kepler.MassUnit.SOLAR, 1))
	broken.bodies.append(_body(&"b", &"", 1, Kepler.MassUnit.SOLAR, 1))
	var lost := _body(&"c", &"nowhere", 1, Kepler.MassUnit.EARTH, 1, _orbit(1, Kepler.DistanceUnit.AU))
	broken.bodies.append(lost)
	var flung := _orbit(1, Kepler.DistanceUnit.AU)
	flung.eccentricity = 1.2
	broken.bodies.append(_body(&"d", &"a", 1, Kepler.MassUnit.EARTH, 1, flung))
	broken.bodies.append(_body(&"e", &"a", 1, Kepler.MassUnit.EARTH, 1))
	var problems := " ".join(broken.validate())
	assert_string_contains(problems, "more than one root")
	assert_string_contains(problems, "c: unknown parent nowhere")
	assert_string_contains(problems, "d: eccentricity")
	assert_string_contains(problems, "e: has a parent but no orbit")
	assert_eq(system.validate(), PackedStringArray())


func test_a_massless_parent_is_reported() -> void:
	system.bodies.append(_body(&"tender", &"babylon_5", 0, Kepler.MassUnit.KILOGRAMS, 0.01,
			_orbit(10, Kepler.DistanceUnit.KILOMETRES)))
	assert_string_contains(" ".join(system.validate()), "tender: parent babylon_5 has no mass")


func test_an_invalid_system_answers_safely_instead_of_crashing() -> void:
	var looped := CelestialSystem.new()
	looped.bodies.append(_body(&"a", &"b", 1, Kepler.MassUnit.SOLAR, 1, _orbit(1, Kepler.DistanceUnit.AU)))
	looped.bodies.append(_body(&"b", &"a", 1, Kepler.MassUnit.SOLAR, 1, _orbit(1, Kepler.DistanceUnit.AU)))
	var broken := Ephemeris.new(looped)
	assert_push_error("no root body")
	assert_false(broken.valid)
	assert_eq(broken.position_of(&"a", 10.0), Vector3.ZERO)
	assert_eq(broken.gravity_at(Vector3.ONE, 10.0), Vector3.ZERO)
	assert_eq(broken.soi_body_at(Vector3.ONE, 10.0), &"")


# soi_body_at remembers its last answer: a ship asks twice a tick from the same
# place, for "stopped" and for gravity (2026-12-26).

## One ephemeris is asked in the order ships ask, repeats included; a new one,
## with nothing remembered, says what each answer should have been.
func test_asking_again_gives_what_a_fresh_ephemeris_would() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 26
	var wrong := 0
	var bodies := {}
	for i in 1500:
		var t: float = [0.0, 1.0 / 60.0, 2 * HOUR, 9 * HOUR][rng.randi_range(0, 3)]
		var near: StringName = [&"epsilon_iii", &"moon", &"babylon_5"][rng.randi_range(0, 2)]
		var direction := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		# From beside it to well outside every reach.
		var place := ephemeris.position_of(near, t) + direction * pow(10.0, rng.randf_range(3.0, 11.0))
		for time: float in [t, t + 1.0 / 60.0, t]:  # A replay asks for other ticks in between.
			var fresh := Ephemeris.new(system)
			var body := fresh.soi_body_at(place, time)
			bodies[body] = true
			if ephemeris.reference_body_at(place, time) != fresh.reference_body_at(place, time) \
					or ephemeris.gravity_at(place, time) != fresh.gravity_at(place, time) \
					or ephemeris.soi_body_at(place, time) != body \
					or ephemeris.gravity_at(place, time) != fresh.gravity_at(place, time):
				wrong += 1
	assert_eq(wrong, 0, "answers that differ")
	assert_eq(bodies.size(), 3, "places in every body's reach were tried")


func test_the_same_place_at_another_time_is_another_question() -> void:
	var place := ephemeris.position_of(&"moon", 0.0) + Vector3(2.0e6, 0, 0)
	assert_eq(ephemeris.soi_body_at(place, 0.0), &"moon")
	assert_eq(ephemeris.soi_body_at(place, 5 * HOUR), &"epsilon_iii", "the moon has moved on")
	assert_eq(ephemeris.soi_body_at(place, 0.0), &"moon")
	assert_eq(ephemeris.soi_body_at(place + Vector3(1.0e9, 0, 0), 0.0), &"epsilon_eridani")
