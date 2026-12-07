extends GutTest
## Kepler (addons/kepler): one body on a Keplerian orbit around its parent.
## Elements go in (ecliptic convention, Z up); position and velocity come out
## in Godot's frame (Y up), in metres and metres per second.

const DAY := 86400.0


func _elements(a_m: float, e := 0.0, i_deg := 0.0, node_deg := 0.0,
		peri_deg := 0.0, m0_deg := 0.0) -> OrbitElements:
	var o := OrbitElements.new()
	o.semi_major_axis = a_m
	o.distance_unit = Kepler.DistanceUnit.METRES
	o.eccentricity = e
	o.inclination_deg = i_deg
	o.ascending_node_deg = node_deg
	o.argument_of_periapsis_deg = peri_deg
	o.mean_anomaly_deg = m0_deg
	return o


func test_units_convert_to_metres_and_gm() -> void:
	var o := OrbitElements.new()
	o.semi_major_axis = 1.0
	o.distance_unit = Kepler.DistanceUnit.AU
	assert_eq(o.semi_major_axis_m(), 149_597_870_700.0)
	o.distance_unit = Kepler.DistanceUnit.KILOMETRES
	assert_eq(o.semi_major_axis_m(), 1000.0)
	assert_eq(Kepler.gm(1.0, Kepler.MassUnit.SOLAR), Kepler.GM_SUN)
	assert_eq(Kepler.gm(1.0, Kepler.MassUnit.EARTH), Kepler.GM_EARTH)
	assert_eq(Kepler.gm(1.0, Kepler.MassUnit.JUPITER), Kepler.GM_JUPITER)
	assert_almost_eq(Kepler.gm(5.9722e24, Kepler.MassUnit.KILOGRAMS), Kepler.GM_EARTH, 1e11)


func test_keplers_third_law_in_solar_units() -> void:
	# P[yr]^2 = a[AU]^3 / M[Msun]: the Earth's year round the Sun alone.
	var period := Kepler.period(Kepler.GM_SUN, Kepler.AU)
	assert_almost_eq(period / DAY, 365.2568, 0.001)


func test_keplers_equation_is_solved_for_every_anomaly_and_eccentricity() -> void:
	for e in [0.0, 0.1, 0.5, 0.8, 0.95]:
		for step in 73:
			var m := -PI + step * TAU / 72.0
			var big_e := Kepler.eccentric_anomaly(m, e)
			assert_almost_eq(big_e - e * sin(big_e), m, 1e-12, "e=%s M=%s" % [e, m])


func test_a_circular_orbit_keeps_its_radius_and_speed() -> void:
	var mu := Kepler.GM_EARTH
	var a := 4.2e7
	var o := _elements(a)
	for t in [0.0, 1234.5, 86400.0, 3.0e8]:
		var s := Kepler.state_at(o, mu, t)
		assert_almost_eq(s.position.length(), a, 1e-4)
		assert_almost_eq(s.velocity.length(), sqrt(mu / a), 1e-9)


func test_an_orbit_returns_to_its_start_after_one_period() -> void:
	var o := _elements(1.0e8, 0.3, 20.0, 40.0, 60.0, 10.0)
	var period := Kepler.period(Kepler.GM_EARTH, 1.0e8)
	var start := Kepler.state_at(o, Kepler.GM_EARTH, 0.0)
	var later := Kepler.state_at(o, Kepler.GM_EARTH, period * 1000.0)
	assert_almost_eq((later.position - start.position).length(), 0.0, 1e-2)


func test_an_eccentric_orbit_has_periapsis_and_apoapsis_where_expected() -> void:
	var a := 1.0e9
	var e := 0.6
	var peri := Kepler.state_at(_elements(a, e, 0, 0, 0, 0), Kepler.GM_SUN, 0.0)
	var apo := Kepler.state_at(_elements(a, e, 0, 0, 0, 180), Kepler.GM_SUN, 0.0)
	assert_almost_eq(peri.position.length(), a * (1 - e), 1e-5)
	assert_almost_eq(apo.position.length(), a * (1 + e), 1e-5)
	# With all angles zero, periapsis lies on +x in both conventions.
	assert_almost_eq(peri.position.x, a * (1 - e), 1e-5)


func test_speed_follows_vis_viva() -> void:
	var mu := Kepler.GM_JUPITER
	var a := 6.7e8
	var o := _elements(a, 0.4, 12, 30, 45, 0)
	for t in [0.0, 10000.0, 55555.0, 200000.0]:
		var s := Kepler.state_at(o, mu, t)
		var expected := sqrt(mu * (2.0 / s.position.length() - 1.0 / a))
		assert_almost_eq(s.velocity.length(), expected, 1e-6)


func test_velocity_is_the_rate_of_change_of_position() -> void:
	var mu := Kepler.GM_EARTH
	var o := _elements(3.3e7, 0.2, 30, 50, 70, 15)
	var h := 0.01
	for t in [0.0, 5000.0, 40000.0]:
		var before := Kepler.state_at(o, mu, t - h).position
		var after := Kepler.state_at(o, mu, t + h).position
		var numeric := (after - before) / (2 * h)
		var exact := Kepler.state_at(o, mu, t).velocity
		assert_almost_eq((numeric - exact).length(), 0.0, 1e-4)


func test_a_prograde_ecliptic_orbit_turns_anticlockwise_seen_from_above() -> void:
	# Godot is Y up: an orbit in the ecliptic plane lies in XZ, its angular
	# momentum along +Y.
	var s := Kepler.state_at(_elements(1.0e8), Kepler.GM_EARTH, 1000.0)
	assert_almost_eq(s.position.y, 0.0, 1e-6)
	var normal := s.position.cross(s.velocity).normalized()
	assert_almost_eq(normal.distance_to(Vector3.UP), 0.0, 1e-12)


func test_inclination_lifts_the_orbit_out_of_the_plane() -> void:
	var a := 1.0e8
	var period := Kepler.period(Kepler.GM_EARTH, a)
	var highest := 0.0
	for step in 360:
		var s := Kepler.state_at(_elements(a, 0, 30), Kepler.GM_EARTH, period * step / 360.0)
		highest = maxf(highest, s.position.y)
	assert_almost_eq(highest, a * sin(deg_to_rad(30.0)), a * 1e-4)


func test_ecliptic_to_godot_maps_z_up_to_y_up() -> void:
	assert_eq(Kepler.ecliptic_to_godot(Vector3(1, 0, 0)), Vector3(1, 0, 0))
	assert_eq(Kepler.ecliptic_to_godot(Vector3(0, 1, 0)), Vector3(0, 0, -1))
	assert_eq(Kepler.ecliptic_to_godot(Vector3(0, 0, 1)), Vector3(0, 1, 0))


func test_sphere_of_influence_of_the_earth() -> void:
	var r := Kepler.soi_radius(Kepler.AU, Kepler.GM_EARTH, Kepler.GM_SUN)
	assert_almost_eq(r / 1.0e9, 0.925, 0.005)
