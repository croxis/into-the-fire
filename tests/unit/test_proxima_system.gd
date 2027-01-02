extends GutTest
## Proxima Centauri as content (b5:proxima_centauri, a CelestialSystem; its zone is
## b5:proxima; owner, 2026-12-24): the star, its planets d, b and c from exoplanet data,
## and Babylon 5's Proxima III between b and c. Proxima Station and the jump gate share a
## 20,000 km orbit of it, 300 km apart. Sources: documentation/star_systems.md, Proxima.

const DAY := 86400.0
const KM := 1000.0

var bodies: CelestialSystem
var ephemeris: Ephemeris


func before_each() -> void:
	bodies = load(Content.path_of(&"b5:proxima_centauri")) as CelestialSystem
	ephemeris = Ephemeris.new(bodies)


## The period a planet's orbit would have if it moved: they are held for now.
func _period_days(id: StringName) -> float:
	var star := bodies.find(&"proxima_centauri")
	var body := bodies.find(id)
	return TAU * sqrt(pow(body.orbit.semi_major_axis * Kepler.AU, 3) / star.gm()) / DAY


func test_proxima_is_a_valid_celestial_system() -> void:
	assert_not_null(bodies)
	assert_eq(bodies.validate(), PackedStringArray())
	assert_false(bodies.find(&"proxima_centauri").pulls_ships)


func test_the_planets_have_their_measured_orbits() -> void:
	# Suarez Mascareno et al. 2025 for d and b; Kervella et al. 2026 (Gaia DR4) for c.
	var periods := {&"proxima_d": 5.123, &"proxima_b": 11.185, &"proxima_iii": 19.36, &"proxima_c": 2106.0}
	for id: StringName in periods:
		assert_almost_eq(_period_days(id), periods[id] as float, (periods[id] as float) * 0.01, id)
		assert_eq(ephemeris.position_of(id, 1.0e8), ephemeris.position_of(id, 0.0), "%s is held" % id)


func test_proxima_iii_is_the_third_planet() -> void:
	var out: Array[StringName] = [&"proxima_d", &"proxima_b", &"proxima_iii", &"proxima_c"]
	for i in out.size() - 1:
		assert_lt(bodies.find(out[i]).orbit.semi_major_axis, bodies.find(out[i + 1]).orbit.semi_major_axis)
	var iii := bodies.find(&"proxima_iii")
	assert_almost_eq(iii.orbit.semi_major_axis, 0.07, 1e-9)
	assert_almost_eq(iii.mass, 0.9, 1e-9)


func test_the_station_and_gate_share_an_orbit_300_km_apart() -> void:
	for t: float in [0.0, 3600.0, 1.0e5]:
		var planet := ephemeris.position_of(&"proxima_iii", t)
		var station := ephemeris.position_of(&"proxima_station", t)
		var gate := ephemeris.position_of(&"jump_gate", t)
		assert_almost_eq(station.distance_to(planet), 20000.0 * KM, 1.0)
		assert_almost_eq(gate.distance_to(planet), 20000.0 * KM, 300.0 * KM)
		assert_almost_eq(gate.distance_to(station), 300.0 * KM, 1.0)
		assert_eq(ephemeris.soi_body_at(gate, t), &"proxima_iii")
	assert_almost_eq(ephemeris.period_of(&"proxima_station") / 3600.0, 8.24, 0.02)


func test_a_ship_stopped_anywhere_between_them_moves_with_them() -> void:
	# Else it would be stopped relative to the planet there, and the station and gate
	# would leave it behind at 4.2 km/s.
	var station := ephemeris.position_of(&"proxima_station", 0.0)
	var gate := ephemeris.position_of(&"jump_gate", 0.0)
	for part: float in [0.0, 0.25, 0.5, 0.6, 0.75, 1.0]:
		assert_almost_eq(ephemeris.reference_velocity_at(station.lerp(gate, part), 0.0),
				ephemeris.velocity_of(&"proxima_station", 0.0), Vector3.ONE * 0.001, "%s of the way" % part)


func test_proxima_iii_is_well_lit_from_the_station_at_the_start() -> void:
	var planet := ephemeris.position_of(&"proxima_iii", 0.0)
	var to_station := (ephemeris.position_of(&"proxima_station", 0.0) - planet).normalized()
	assert_gt(0.5 * (1.0 + to_station.dot(-planet.normalized())), 0.7)


func test_the_zone_draws_every_body_and_the_sky_from_proxima() -> void:
	var system := Content.instantiate(&"b5:proxima") as System
	add_child_autofree(system)
	assert_eq(system.star_name, "Proxima Centauri")
	var sky := system.get_node("SystemSky") as SystemSky
	assert_true(sky.body_scenes.has(&"proxima_centauri"))
	for id in [&"proxima_d", &"proxima_b", &"proxima_iii", &"proxima_c"]:
		assert_true(sky.body_looks.has(id), id)
	var catalog := StarCatalogs.require()
	var field := system.get_node("StarField")
	await wait_process_frames(2)
	var here: Vector3 = field.celestial_coords
	assert_almost_eq(here, catalog.get_star_position("Proxima Centauri") as Vector3, Vector3.ONE * 1e-4)
	# Alpha Centauri's two stars are close by, but past the 0.01 parsecs within which the
	# shader hides the system's own star.
	for star: String in ["Rigil Kentaurus", "Toliman"]:
		assert_between((catalog.get_star_position(star) as Vector3).distance_to(here), 0.02, 0.1, star)


# In the scenarios ---------------------------------------------------------------

func _world(scenario: StringName) -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = scenario
	assert_true(galaxy.start_new_world())
	return galaxy


func _minutes(galaxy: Galaxy, minutes: int) -> void:
	var start := NetworkTime.tick + 1
	galaxy.economy_tick.advance_to(start)
	for quarter in range(1, minutes * 4 + 1):
		galaxy.economy_tick.advance_to(start + quarter * 15 * NetworkTime.tickrate)


func test_the_sandbox_and_testbox_have_the_colony() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var galaxy := _world(id)
		var proxima := galaxy.zones.system_for_content(&"b5:proxima")
		assert_not_null(proxima, id)
		if proxima == null:
			continue
		var station := proxima.get_node_or_null("ships/Proxima Station") as Ship
		var gate := proxima.get_node_or_null("ships/Proxima Jump Gate") as SpaceObject
		assert_not_null(station, id)
		assert_not_null(gate, id)
		if station == null or gate == null:
			continue
		assert_almost_eq(station.global_position.distance_to(gate.global_position), 300.0 * KM, 100.0)
		assert_eq(station.faction.resource_name, "Proxima Colony")
		assert_eq(station.faction.parent_faction.resource_name, "Earth Alliance")
		assert_true(station.faction.accept_players)
		var scenario := load(Content.path_of(id)) as Scenario
		var people := scenario.bodies.filter(func(b: BodyEconomy) -> bool: return b.body_id == &"proxima_iii")
		assert_eq(people.size(), 1)
		assert_eq(people[0].civilian_population, 130_000_000)
		galaxy.free()


func test_sol_and_proxima_are_4_24_light_years_apart_in_hyperspace() -> void:
	var galaxy := _world(&"b5:sandbox")
	var proxima := galaxy.zones.system_for_content(&"b5:proxima")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	assert_almost_eq(proxima.hyperspace_point.distance_to(sol.hyperspace_point), 4.2465 * 30000.0, 500.0)


func test_cargo_shuttles_can_make_the_trip_to_io_and_babylon_5() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var galaxy := _world(id)
		var station: Ship = galaxy.zones.system_for_content(&"b5:proxima").get_node("ships/Proxima Station")
		var io: Ship = galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/Io Trade Station")
		var b5: Ship = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")
		for other: Ship in [io, b5]:
			var trip := NpcTravel.seconds_between(galaxy, station, other) + NpcTravel.seconds_between(galaxy, other, station)
			assert_lt(trip, CommanderCargo.MAX_TRIP, "%s: %s" % [id, other.name])


func test_the_station_makes_machined_parts_from_ore() -> void:
	var galaxy := _world(&"b5:testbox")
	var station: Ship = galaxy.zones.system_for_content(&"b5:proxima").get_node("ships/Proxima Station")
	var parts := station.cargo.units(&"b5:machined_parts")
	var ore := station.cargo.units(&"b5:common_ore")
	var food := station.cargo.units(&"b5:foodstuffs")
	var fund := (station.get_component(Market) as Market).fund()
	var money := fund.balance
	_minutes(galaxy, 30)
	assert_gt(station.cargo.units(&"b5:machined_parts"), parts)
	assert_lt(station.cargo.units(&"b5:common_ore"), ore)
	assert_eq(station.cargo.units(&"b5:foodstuffs"), food, "the 130 million feed themselves")
	assert_eq(fund.balance, money, "nor fill its fund")


func test_ore_comes_from_io_and_parts_go_to_babylon_5() -> void:
	# The chain, as the stations' own commanders see it on a new world.
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var galaxy := _world(id)
		var station: Ship = galaxy.zones.system_for_content(&"b5:proxima").get_node("ships/Proxima Station")
		var io: Ship = galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/Io Trade Station")
		var b5: Ship = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")
		var market := func(s: Ship) -> Market: return s.get_component(Market) as Market
		assert_gt(market.call(station).quote_sell(&"b5:common_ore", 100), market.call(io).quote_buy(&"b5:common_ore", 100), id)
		assert_gt(market.call(b5).quote_sell(&"b5:machined_parts", 100), market.call(station).quote_buy(&"b5:machined_parts", 100), id)
		galaxy.free()


func test_a_raider_at_the_station_is_remembered() -> void:
	# The station is 300 km from the gate help comes out of. Forgotten there, a raid on
	# it would bring no escorts and no reinforcements.
	var galaxy := _world(&"b5:testbox")
	var proxima := galaxy.zones.system_for_content(&"b5:proxima")
	var station := proxima.get_node("ships/Proxima Station") as Ship
	var raider := Content.instantiate(&"b5:raider_fighter") as Ship
	raider.ship_id = galaxy.ids.next_ship()
	raider.position = station.global_position + Vector3(0, 0, 5000)
	proxima.add_object(raider)
	raider.faction_id = galaxy.factions.find_by_name("Raiders").faction_id
	ThreatMemory.remember(station.faction, raider, proxima, 0.0)
	assert_true(ThreatMemory.threats_in(station.faction, String(proxima.name)).has(raider.ship_id))
