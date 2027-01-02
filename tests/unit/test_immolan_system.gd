extends GutTest
## Immolan as content (b5:beta_hydri, a CelestialSystem; its zone is b5:immolan;
## owner, 2027-01-01): Beta Hydri with the one planet built, Immolan V, in the
## star's habitable zone. The Centauri trade station and the jump gate share an
## orbit 1,000 km above it, 250 km apart. Sandbox only.

const KM := 1000.0
const RADIUS := 6371.0 * KM
const ORBIT := RADIUS + 1000.0 * KM
## Habitable zone of 3.45 solar luminosities, AU (an estimate).
const HZ_INNER := 1.74
const HZ_OUTER := 3.10

var bodies: CelestialSystem
var ephemeris: Ephemeris


func before_each() -> void:
	bodies = load(Content.path_of(&"b5:beta_hydri")) as CelestialSystem
	ephemeris = Ephemeris.new(bodies)


func _sandbox() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	return galaxy


func test_it_is_one_earth_sized_planet_in_the_habitable_zone() -> void:
	assert_eq(bodies.validate(), PackedStringArray())
	assert_false(bodies.find(&"beta_hydri").pulls_ships)
	var planet := bodies.find(&"immolan_v")
	assert_eq(planet.mass, 1.0)
	assert_eq(planet.radius_km, 6371.0)
	assert_between(planet.orbit.semi_major_axis, HZ_INNER, HZ_OUTER)
	assert_eq(bodies.bodies.size(), 4, "star, planet, station, gate")


func test_the_station_and_gate_share_an_orbit_250_km_apart() -> void:
	for t: float in [0.0, 1500.0, 3100.0, 1.0e5]:
		var planet := ephemeris.position_of(&"immolan_v", t)
		var station := ephemeris.position_of(&"immolan_station", t)
		var gate := ephemeris.position_of(&"jump_gate", t)
		assert_almost_eq(station.distance_to(planet), ORBIT, 1.0, "station at %s" % t)
		assert_almost_eq(gate.distance_to(planet), ORBIT, 1.0, "gate at %s" % t)
		assert_almost_eq(gate.distance_to(station), 250.0 * KM, 100.0, "apart at %s" % t)


func test_a_ship_between_them_is_in_one_of_their_frames() -> void:
	# Outside both it would be stopped relative to the planet, and both would leave it
	# behind at 7 km/s.
	for t: float in [0.0, 1500.0, 3100.0]:
		var station := ephemeris.position_of(&"immolan_station", t)
		var gate := ephemeris.position_of(&"jump_gate", t)
		for part: float in [0.0, 0.25, 0.49, 0.51, 0.75, 1.0]:
			assert_has([&"immolan_station", &"jump_gate"],
					ephemeris.reference_body_at(station.lerp(gate, part), t), "%s of the way" % part)


func test_the_planet_is_well_lit_from_the_station_at_the_start() -> void:
	var planet := ephemeris.position_of(&"immolan_v", 0.0)
	var to_station := (ephemeris.position_of(&"immolan_station", 0.0) - planet).normalized()
	assert_gt(0.5 * (1.0 + to_station.dot(-planet.normalized())), 0.7)


func test_the_zone_draws_it_under_beta_hydri() -> void:
	var system := Content.instantiate(&"b5:immolan") as System
	add_child_autofree(system)
	assert_eq(system.title(), "Immolan")
	assert_eq(system.star_name, "bayer:Bet Hyi")
	var sky := system.get_node("SystemSky") as SystemSky
	assert_true(sky.body_scenes.has(&"beta_hydri"))
	assert_true(sky.body_looks.has(&"immolan_v"))
	var catalog := StarCatalogs.require()
	await wait_process_frames(2)
	assert_almost_eq(system.get_node("StarField").celestial_coords as Vector3,
			catalog.get_star_position("bayer:Bet Hyi") as Vector3, Vector3.ONE * 1e-4)


func test_the_sandbox_has_the_colony_station_and_gate() -> void:
	var galaxy := _sandbox()
	var immolan := galaxy.zones.system_for_content(&"b5:immolan")
	assert_not_null(immolan)
	if immolan == null:
		return
	var station := immolan.get_node_or_null("ships/Immolan Station") as Ship
	var gate := immolan.get_node_or_null("ships/Immolan Jump Gate") as SpaceObject
	assert_not_null(station)
	assert_not_null(gate)
	if station == null or gate == null:
		return
	assert_eq(station.ship_class, "Centauri Trade Station")
	assert_eq(station.faction.resource_name, "Centauri")
	assert_almost_eq(station.global_position.distance_to(gate.global_position), 250.0 * KM, 500.0)
	var scenario := load(Content.path_of(&"b5:sandbox")) as Scenario
	var people := scenario.bodies.filter(func(b: BodyEconomy) -> bool: return b.body_id == &"immolan_v")
	assert_eq(people.size(), 1)
	assert_eq(people[0].civilian_population, 84_000_000)
	assert_has(people[0].resource_tags, &"temple_to_gon")
	assert_eq(scenario.claimed_systems.get(&"b5:immolan"), "Centauri")


func test_it_has_a_place_and_a_beam_in_hyperspace() -> void:
	var galaxy := _sandbox()
	var immolan := galaxy.zones.system_for_content(&"b5:immolan")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	assert_almost_eq(immolan.hyperspace_point.distance_to(sol.hyperspace_point), 24.4 * 30000.0, 3000.0)
	var hyperspace := galaxy.zones.hyperspace()
	var beacon := hyperspace.get_node("ships/Immolan Beacon") as SpaceObject
	assert_true(hyperspace.beams.list().any(func(beam: Array) -> bool: return beam.has(beacon)))


# The gate, on a far tighter orbit than any other (7.4 m/s^2) ----------------------

const Ticks := preload("res://tests/unit/ticks.gd")


func _open_gate(galaxy: Galaxy, from_tick: int) -> SpaceObject:
	var gate := galaxy.zones.system_for_content(&"b5:immolan").get_node("ships/Immolan Jump Gate") as SpaceObject
	var drive: JumpDrive = gate.get_component(JumpDrive)
	assert_true(drive.open(from_tick))
	var tick := from_tick
	while drive.jump_point() == null and tick < from_tick + 900:
		await Ticks.run(10, tick, 10)
		tick += 10
	assert_not_null(drive.jump_point(), "the gate's vortex opened")
	return drive.jump_point()


func test_a_ride_ends_past_the_transition_all_round_the_orbit() -> void:
	var galaxy := _sandbox()
	var point: SpaceObject = await _open_gate(galaxy, 0)
	if point == null:
		return
	var hazard: VortexHazard = point.get_component(VortexHazard)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	System.find_for(point).add_ship(ship)
	var orbit := ceili(System.find_for(point).ephemeris.period_of(&"jump_gate") / NetworkTime.ticktime)
	assert_gt(orbit, 0)
	var worst := 0.0
	for i in 48:
		var tick := orbit * i / 48
		var frame := hazard.frame_at(tick).orthonormalized()
		var at := Transform3D(frame.basis, frame * Vector3(100, 0, -5))
		ship.rides.entry = null
		ship.rides.begin_entry(hazard, at, OrbitRails.velocity_of(point, tick) + frame.basis * Vector3(0, 0, -200), tick)
		for after in [0, EntryRide.LOST_TICKS]:
			var end: int = ship.rides.entry.end_tick + after
			var depth := -(hazard.frame_at(end).affine_inverse() * ship.rides.entry.transform_at(end).origin).z
			worst = maxf(worst, absf(depth - hazard.transition_depth - EntryRide.PAST_TRANSITION))
	assert_lt(worst, 0.1, "metres off its place in the vortex, at worst")
	ship.rides.entry = null


func test_a_ship_flies_into_the_gate_and_reaches_hyperspace() -> void:
	var galaxy := _sandbox()
	var point: SpaceObject = await _open_gate(galaxy, 0)
	if point == null:
		return
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	var tick := 900
	while not timeline.is_open(tick) and tick < 2700:
		tick += 10
	await Ticks.run(1, tick)
	tick += 1
	var frame := (point.get_component(VortexHazard) as VortexHazard).frame_at(tick).orthonormalized()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.name = "Jumper"
	System.find_for(point).add_ship(fighter)
	fighter.place(Transform3D(frame.basis, frame * Vector3(0, 0, 300)))
	fighter.linear_velocity = OrbitRails.velocity_of(point, tick) + frame.basis * Vector3(0, 0, -200)
	var arrived: Ship = null
	for i in 40:
		await Ticks.run(10, tick, 10)
		tick += 10
		for ship in galaxy.zones.hyperspace().get_ships():
			if ship.name == "Jumper":
				arrived = ship
		if arrived:
			break
	assert_not_null(arrived, "it reached hyperspace whole")
	if arrived and arrived.rides.exit:
		assert_between(arrived.rides.exit.exit_speed, 200.0, 260.0, "its own speed, not the orbit's 7 km/s")


# Docking at a station doing 7.4 km/s ---------------------------------------------

func test_npc_craft_dock_at_the_station() -> void:
	var galaxy := _sandbox()
	var immolan := galaxy.zones.system_for_content(&"b5:immolan")
	var station := immolan.get_node("ships/Immolan Station") as Ship
	var tick := 2
	for content: StringName in [&"b5:aurora_starfury", &"b5:ea_shuttle_cargo"]:
		var craft: Ship = Content.instantiate(content)
		craft.name = "Visitor"
		craft.ship_id = galaxy.ids.next_ship()
		craft.faction_id = galaxy.factions.find_by_name("Jovian Colonies").faction_id
		immolan.add_ship(craft)
		await Ticks.run(2, tick)
		tick += 2
		var pilot := craft.spawn_crew(Character.pilot_data("Visiting", craft.faction_id, 1, galaxy.ids.next_pilot()))
		var seat := "Cockpit" if craft.has_node("Consoles/Cockpit") else "ConsoleHelm"
		(craft.get_node("Consoles/" + seat) as Console).occupy(pilot)
		var lane := station.deck.request_dock(craft)
		assert_not_null(lane, "%s cleared" % content)
		if lane == null:
			continue
		var way := BayApproach.to(station, craft.global_position, lane)
		var outward := (way[0] - way[1]).normalized()
		craft.place(Transform3D(Basis.looking_at(-outward), way[1] + outward * 200.0))
		NetworkTime._tick = tick  # The station's velocity now, not at the test's tick 0.
		craft.linear_velocity = station.motion_velocity() - outward * 15.0
		NetworkTime._tick = 0
		pilot.ai_pilot.dock(station, craft.global_position, lane)
		pilot.ai_pilot.docking().stage = BayDocking.Stage.IN
		# A physics frame a tick, as in the game: skipping frames, a bay doing 7.4 km/s
		# is left kilometres behind the craft flying into it.
		var end := tick + 60 * 30
		while is_instance_valid(craft) and not craft.is_queued_for_deletion() and tick < end:
			await Ticks.run(30, tick)
			tick += 30
		assert_true(not is_instance_valid(craft) or craft.is_queued_for_deletion(), "%s docked" % content)
