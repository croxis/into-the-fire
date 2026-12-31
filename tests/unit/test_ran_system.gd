extends GutTest
## Ran (Epsilon Eridani) as content: its bodies on Kepler rails (b5:epsilon_eridani,
## a CelestialSystem) and its zone (b5:ran), whose Ephemeris places them by the
## netfox tick. Values: design doc "Star systems and celestial bodies"
## (owner 2026-12-06): Epsilon III fixed at 1.058 AU, its Luna-ratio moon at
## 33,000 km, Babylon 5 at 22,000 km with a 300 km frame, and the jump gate
## 50 km from B5 (owner, 2026-12-12: 22,000 km orbit).

const HOUR := 3600.0

var bodies: CelestialSystem
var ephemeris: Ephemeris


func before_each() -> void:
	bodies = load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem
	ephemeris = Ephemeris.new(bodies)


func test_epsilon_eridani_is_a_valid_celestial_system() -> void:
	assert_not_null(bodies)
	assert_eq(bodies.validate(), PackedStringArray())
	for id in [&"epsilon_eridani", &"epsilon_iii", &"epsilon_iii_moon", &"babylon_5", &"jump_gate"]:
		assert_not_null(bodies.find(id), id)


func test_epsilon_iii_is_fixed_1_058_au_from_its_star() -> void:
	var start := ephemeris.position_of(&"epsilon_iii", 0.0)
	assert_almost_eq(start.length(), 1.058 * Kepler.AU, 1.0)
	assert_eq(ephemeris.position_of(&"epsilon_iii", 1.0e7), start)
	assert_almost_eq(ephemeris.gravity_at(start + Vector3(0, 4778.0e3, 0), 0.0).length(), 0.75 * 9.80665, 0.02,
			"0.75 g at its surface")


func test_the_star_does_not_pull_ships() -> void:
	assert_false(bodies.find(&"epsilon_eridani").pulls_ships)


func test_babylon_5_orbits_at_22000_km_with_the_moon_60_degrees_ahead_at_tick_0() -> void:
	# Moved in from the moon's orbit (owner, 2026-12-12) so the gate's exit looks at
	# B5 against the planet; it is no longer at the moon's L5.
	assert_almost_eq(ephemeris.velocity_of(&"babylon_5", 0.0).length(), 2764.7, 0.5)
	assert_almost_eq(ephemeris.period_of(&"babylon_5") / HOUR, 13.89, 0.01)
	var planet := ephemeris.position_of(&"epsilon_iii", 0.0)
	var moon := ephemeris.position_of(&"epsilon_iii_moon", 0.0) - planet
	var station := ephemeris.position_of(&"babylon_5", 0.0) - planet
	assert_almost_eq(station.length(), 22000.0e3, 1.0)
	assert_almost_eq(rad_to_deg(station.angle_to(moon)), 60.0, 1e-6)
	assert_gt(station.cross(moon).y, 0.0, "the moon leads")


func test_babylon_5_has_a_300_km_frame_outside_the_moons_soi() -> void:
	assert_eq(bodies.find(&"babylon_5").reference_radius_km, 300.0)
	var station := ephemeris.position_of(&"babylon_5", 0.0)
	assert_eq(ephemeris.soi_body_at(station, 0.0), &"epsilon_iii")
	assert_eq(ephemeris.reference_body_at(station + Vector3(0, 200.0e3, 0), 0.0), &"babylon_5")
	assert_almost_eq(ephemeris.soi_radius_of(&"epsilon_iii_moon") / 1000.0, 5710.0, 10.0)


func test_the_jump_gate_body_rides_babylon_5_50_km_off() -> void:
	# The Ran scenarios' gate rides it (its own frame, owner 2026-12-12).
	for t in [0.0, 5 * HOUR, 3.0e7]:
		var station := ephemeris.position_of(&"babylon_5", t)
		var gate := ephemeris.position_of(&"jump_gate", t)
		assert_almost_eq(gate - station, Vector3(50000.0, 0, 0), Vector3.ONE * 1e-3, "t=%s" % t)
		assert_eq(ephemeris.velocity_of(&"jump_gate", t), ephemeris.velocity_of(&"babylon_5", t))


func test_the_gate_looks_at_babylon_5_with_the_planet_behind_it_at_tick_0() -> void:
	# The exit view (owner, 2026-12-12): the gate rides 50 km from B5, away from the
	# planet, and its ships leave along its local +X, turned to point at B5.
	var scenario: Scenario = load("res://content/scenarios/sandbox.tres")
	var gate: ScenarioShip = scenario.ships.filter(func(e: ScenarioShip) -> bool:
		return e.content_id == &"b5:jump_gate" and e.system == &"b5:ran")[0]
	assert_eq(gate.rails_body, &"jump_gate")
	var planet := ephemeris.position_of(&"epsilon_iii", 0.0)
	var station := ephemeris.position_of(&"babylon_5", 0.0)
	var at := ephemeris.position_of(&"jump_gate", 0.0) + gate.rails_offset
	var forward := Basis.from_euler(gate.rotation_degrees * (PI / 180.0)) * Vector3.RIGHT
	assert_lt(rad_to_deg((station - at).angle_to(forward)), 0.1, "ships leave toward B5")
	assert_lt(rad_to_deg((planet - at).angle_to(forward)), 0.1, "the planet behind it")


func test_a_new_world_opens_with_babylon_5_in_sunlight() -> void:
	# Epsilon III at mean anomaly 0 put B5 straight behind it at tick 0: a
	# fresh playtest opened in total eclipse for about an hour (2026-12-06).
	for t in [0.0, HOUR, 4 * HOUR]:
		var station := ephemeris.position_of(&"babylon_5", t)
		assert_eq(SystemSky.eclipse(ephemeris, &"epsilon_eridani", station, t), 0.0, "t=%s" % t)
	var planet := ephemeris.position_of(&"epsilon_iii", 0.0)
	var sunward := ephemeris.position_of(&"epsilon_eridani", 0.0) - planet
	var station := ephemeris.position_of(&"babylon_5", 0.0) - planet
	assert_lt(rad_to_deg(station.angle_to(sunward)), 90.0, "B5 sees Epsilon III's day side")


func test_the_ran_zone_owns_an_ephemeris_of_its_bodies() -> void:
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	assert_eq(system.celestial_system_id, &"b5:epsilon_eridani")
	assert_not_null(system.ephemeris)
	assert_true(system.ephemeris.valid)
	assert_almost_eq(system.ephemeris.position_of(&"babylon_5", 0.0),
			ephemeris.position_of(&"babylon_5", 0.0), Vector3.ONE * 1e-3)


func test_a_zone_without_bodies_has_no_ephemeris() -> void:
	var system := Content.instantiate(&"b5:hyperspace") as System
	add_child_autofree(system)
	assert_null(system.ephemeris)


func test_ephemeris_time_comes_from_the_tick() -> void:
	assert_eq(System.seconds_at(0.0), 0.0)
	assert_almost_eq(System.seconds_at(60.0 * 3600.0), 3600.0, 1e-9, "60 ticks a second")
	assert_almost_eq(System.seconds_at(90.5), 90.5 / 60.0, 1e-12, "fractional (shown_tick)")


func test_epsilon_iiis_moon_is_a_dry_airless_rocky_procedural_look() -> void:
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	var sky := system.get_node("SystemSky") as SystemSky
	assert_false(sky.body_scenes.has(&"epsilon_iii_moon"), "no plain grey scene over the look")
	var look: BodyLook = sky.body_looks.get(&"epsilon_iii_moon")
	assert_not_null(look)
	if look == null:
		return
	assert_eq(look.kind, BodyLook.Kind.ROCKY)
	assert_null(look.albedo_map)
	assert_eq(look.sea_level, 0.0, "dry")
	assert_eq(look.ice_line, 1.0, "no ice")
	assert_eq(look.atmosphere_strength, 0.0, "airless")


## Owner, 2026-12-31: players read "Epsilon Eridani"; "Ran" stays its name in the
## star catalogue and as a node.
func test_players_read_epsilon_eridani() -> void:
	var ran := Content.instantiate(&"b5:ran") as System
	add_child_autofree(ran)
	assert_eq(ran.title(), "Epsilon Eridani")
	assert_eq(ran.star_name, "Ran")


func test_a_display_name_overrides_the_catalogues_star_name() -> void:
	var system := autofree(System.new()) as System
	system.name = "zone"
	assert_eq(system.title(), "Zone", "neither: the node's name")
	system.star_name = "Ran"
	assert_eq(system.title(), "Ran", "the catalogue's")
	system.display_name = "Epsilon Eridani"
	assert_eq(system.title(), "Epsilon Eridani")
