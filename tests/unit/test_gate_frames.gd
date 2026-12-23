extends GutTest
## Jump gates have their own reference frame, as stations do (owner,
## 2026-12-12, after a Testbox playtest): within 100 km of a gate, "stopped"
## means moving with the gate. Sol's gate orbits Io at about 1.15 km/s, so a
## ship riding out of it, stopped relative to Io instead, was pushed away from
## it by flight assist. Ran's gate rides Babylon 5 at a fixed 50 km offset
## (CelestialBody.offset) and its frame nests inside B5's: nearest wins.

const KM := 1000.0

var system: CelestialSystem
var ephemeris: Ephemeris


func _body(id: StringName, parent: StringName, mass: float, unit: Kepler.MassUnit,
		orbit: OrbitElements = null) -> CelestialBody:
	var b := CelestialBody.new()
	b.id = id
	b.parent_id = parent
	b.mass = mass
	b.mass_unit = unit
	b.orbit = orbit
	return b


func _orbit(a_km: float) -> OrbitElements:
	var o := OrbitElements.new()
	o.semi_major_axis = a_km
	o.distance_unit = Kepler.DistanceUnit.KILOMETRES
	return o


## A planet with a station orbiting it (300 km frame) and a gate riding the
## station 50 km off along +X (100 km frame).
func before_each() -> void:
	system = CelestialSystem.new()
	var star := _body(&"star", &"", 0.82, Kepler.MassUnit.SOLAR)
	star.pulls_ships = false
	system.bodies.append(star)
	var planet_orbit := OrbitElements.new()
	planet_orbit.semi_major_axis = 1.0
	planet_orbit.distance_unit = Kepler.DistanceUnit.AU
	var planet := _body(&"planet", &"star", 0.42, Kepler.MassUnit.EARTH, planet_orbit)
	planet.time_scale = 0.0
	system.bodies.append(planet)
	var station := _body(&"station", &"planet", 0.0, Kepler.MassUnit.KILOGRAMS, _orbit(22000.0))
	station.reference_radius_km = 300.0
	system.bodies.append(station)
	var gate := _body(&"gate", &"station", 0.0, Kepler.MassUnit.KILOGRAMS)
	gate.offset = Vector3(50.0 * KM, 0, 0)
	gate.reference_radius_km = 100.0
	system.bodies.append(gate)
	ephemeris = Ephemeris.new(system)


func _at(id: StringName, t := 0.0) -> Vector3:
	return ephemeris.position_of(id, t)


func test_a_body_with_an_offset_rides_its_parent_there() -> void:
	assert_true(ephemeris.valid, "a massless parent is fine for a body riding at an offset")
	for t in [0.0, 3600.0, 1.0e6]:
		assert_almost_eq(_at(&"gate", t), _at(&"station", t) + Vector3(50.0 * KM, 0, 0), Vector3.ONE * 1e-6)
		assert_eq(ephemeris.velocity_of(&"gate", t), ephemeris.velocity_of(&"station", t))
		assert_eq(ephemeris.acceleration_of(&"gate", t), ephemeris.acceleration_of(&"station", t))
	assert_eq(ephemeris.period_of(&"gate"), INF)
	assert_eq(ephemeris.soi_radius_of(&"gate"), 0.0)
	assert_eq(ephemeris.orientation_of(&"gate", 0.0), Basis.IDENTITY)


func test_a_body_with_neither_orbit_nor_offset_is_a_problem() -> void:
	system.find(&"gate").offset = Vector3.ZERO
	assert_eq(system.validate().size(), 1)


func test_a_body_with_both_orbit_and_offset_is_a_problem() -> void:
	system.find(&"gate").orbit = _orbit(100.0)
	system.find(&"gate").parent_id = &"planet"
	assert_eq(system.validate(), PackedStringArray(["gate: has both an orbit and an offset"]))


func test_a_gates_frame_nests_in_its_stations_and_the_nearer_wins() -> void:
	var gate := _at(&"gate")
	var station := _at(&"station")
	assert_eq(ephemeris.reference_body_at(gate + Vector3(0, 5.0 * KM, 0), 0.0), &"gate")
	assert_eq(ephemeris.reference_body_at(gate + Vector3(90.0 * KM, 0, 0), 0.0), &"gate", "past B5's side")
	assert_eq(ephemeris.reference_body_at(station + Vector3(0, 5.0 * KM, 0), 0.0), &"station",
			"beside the station, though inside the gate's frame")
	assert_eq(ephemeris.reference_body_at(station + Vector3(-200.0 * KM, 0, 0), 0.0), &"station")
	assert_eq(ephemeris.reference_body_at(station + Vector3(0, 400.0 * KM, 0), 0.0), &"planet")


func test_leaving_a_gate_for_its_station_switches_at_once() -> void:
	# Hysteresis is for leaving a frame outward; nearer the station, it is the station's.
	var near_station := _at(&"station") + Vector3(5.0 * KM, 0, 0)
	assert_eq(FrameShift.choose_body(ephemeris, &"gate", near_station, 0.0), &"station")


func test_leaving_a_gate_outward_it_stays_a_little() -> void:
	var gate := _at(&"gate")
	assert_eq(FrameShift.choose_body(ephemeris, &"gate", gate + Vector3(0, 105.0 * KM, 0), 0.0), &"gate")
	assert_eq(FrameShift.choose_body(ephemeris, &"gate", gate + Vector3(0, 115.0 * KM, 0), 0.0), &"station")


func test_sols_gate_has_a_100_km_frame_moving_round_io() -> void:
	var sol := Ephemeris.new(load(Content.path_of(&"b5:sol")) as CelestialSystem)
	assert_true(sol.valid)
	var gate := sol.position_of(&"jump_gate", 0.0)
	assert_eq(sol.reference_body_at(gate + Vector3(0, 0, 90.0 * KM), 0.0), &"jump_gate")
	assert_eq(sol.reference_body_at(gate + Vector3(0, 0, 110.0 * KM), 0.0), &"io")
	var relative := sol.velocity_of(&"jump_gate", 0.0) - sol.velocity_of(&"io", 0.0)
	assert_almost_eq(relative.length(), 1151.0, 5.0, "what stopping relative to Io cost")


## The trade stations ride Sol's gate 50-71 km off, so their 100 km frames reach
## past the gate's. Out there a ship fell into Io's frame, 1.15 km/s off.
func test_a_station_riding_sols_gate_keeps_its_frame_past_the_gates() -> void:
	var sol := Ephemeris.new(load(Content.path_of(&"b5:sol")) as CelestialSystem)
	var gate := sol.position_of(&"jump_gate", 0.0)
	for id: StringName in [&"io_station", &"europa_station_at_gate", &"ganymede_station_at_gate",
			&"callisto_station_at_gate"]:
		var station := sol.position_of(id, 0.0)
		var outward := (station - gate).normalized()
		assert_eq(sol.reference_body_at(station + outward * 90.0 * KM, 0.0), id)
		assert_eq(FrameShift.choose_body(sol, id, station + outward * 105.0 * KM, 0.0), id, "leaving, a little longer")
		assert_eq(FrameShift.choose_body(sol, id, station + outward * 115.0 * KM, 0.0), &"io")


func test_a_ship_out_of_sols_gate_is_stopped_relative_to_the_gate() -> void:
	var sol := Ephemeris.new(load(Content.path_of(&"b5:sol")) as CelestialSystem)
	var t := System.seconds_at(600.0)
	var reference := ShipReference.new()
	reference.update(sol, sol.position_of(&"jump_gate", t) + Vector3(10.0 * KM, 0, 0), t, 600)
	assert_eq(reference.body, &"jump_gate")
	assert_almost_eq(reference.velocity_at(sol, 600, t), sol.velocity_of(&"jump_gate", t), Vector3.ONE * 1e-6)


func test_rans_gate_rides_babylon_5_50_km_off_with_a_100_km_frame() -> void:
	var bodies := load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem
	var ran := Ephemeris.new(bodies)
	assert_true(ran.valid)
	var gate := bodies.find(&"jump_gate")
	assert_eq(gate.parent_id, &"babylon_5")
	assert_eq(gate.offset, Vector3(50.0 * KM, 0, 0))
	assert_eq(gate.reference_radius_km, 100.0)
	var at := ran.position_of(&"jump_gate", 0.0)
	assert_eq(ran.reference_body_at(at + Vector3(0, 1.0 * KM, 0), 0.0), &"jump_gate")
	assert_eq(ran.reference_body_at(ran.position_of(&"babylon_5", 0.0), 0.0), &"babylon_5")


func test_every_scenarios_ran_gate_rides_the_gate_body() -> void:
	for path in ["sandbox", "testbox", "pve", "pvp"]:
		var scenario: Scenario = load("res://content/scenarios/%s.tres" % path)
		for entry: ScenarioShip in scenario.ships:
			if entry.content_id == &"b5:jump_gate":
				assert_eq(entry.rails_body, &"jump_gate", "%s: %s" % [path, entry.ship_name])
				assert_eq(entry.rails_offset, Vector3.ZERO, "%s: %s" % [path, entry.ship_name])
