extends GutTest
## How every NPC finds its way in hyperspace (HyperspaceNav, BeamFlight; #109): along the beams,
## past the beacons between, whatever it is there for. Near and Far have no beam between them: the way is by Hub.

const Ticks := preload("res://tests/unit/ticks.gd")
const Build := preload("res://tests/unit/build.gd")

const NEAR := Vector3(10000, 2000, -5000)
const HUB := NEAR + Vector3(110000, 0, 0)
## Turned 70 degrees at Hub.
const FAR := HUB + Vector3(110000 * 0.342, 0, 110000 * 0.94)

var galaxy: Galaxy
var hyperspace: System
var side: Faction
var _saved_tick := 0
var _destroyed := []


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_destroyed.clear()
	galaxy = Build.galaxy(self)
	galaxy.state.world_seed = 1234
	side = galaxy.factions.create("Earth Alliance")
	for title: String in ["Near", "Hub", "Far"]:
		Build.system(galaxy, title, {"Near": NEAR, "Hub": HUB, "Far": FAR}[title], true)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	hyperspace.beams._beams = hyperspace.beams._beams.filter(func(b: Array) -> bool:
			return b[0] == _beacon("Hub") or b[1] == _beacon("Hub"))
	assert_eq(hyperspace.beams.list().size(), 2)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _beacon(title: String) -> SpaceObject:
	return hyperspace.get_node("ships/%s Beacon" % title)


func _npc(id: StringName, at: Vector3, velocity := Vector3.ZERO) -> Character:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = "Traveller%d" % ship.ship_id
	ship.faction_id = side.faction_id
	hyperspace.add_ship(ship)
	ship.place(Transform3D(Basis.looking_at(NEAR.direction_to(HUB)), at))
	ship.linear_velocity = velocity
	ship.destroyed.connect(func(o: SpaceObject) -> void: _destroyed.append(o.name))
	var pilot := ship.spawn_crew(Character.pilot_data("Navigator", side.faction_id, 1, galaxy.ids.next_pilot()))
	for console: Console in ship.get_node("Consoles").get_children():
		if console.get_capability(HelmCapability):
			assert_true(console.occupy(pilot), "at the helm")
			break
	return pilot


func _travel(pilot: Character, to: String) -> void:
	galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, side.faction_id, {"destination": to}, "Travel to " + to)


func _run(count: int, tick: int) -> int:
	for i in range(0, count, 20):
		NetworkTime._tick = tick + i
		await Ticks.run(20, tick + i, 4)
	NetworkTime._tick = tick + count
	return tick + count


func _ship_in(zone: System, id: int) -> Ship:
	for s in zone.get_ships():
		if s.ship_id == id and not s.is_queued_for_deletion():
			return s
	return null


# --- The way ----------------------------------------------------------------------

func test_the_way_goes_by_the_beacons_between() -> void:
	var along := NEAR.direction_to(HUB)
	assert_eq(HyperspaceNav.way(hyperspace, NEAR + along * 6000.0, FAR), PackedVector3Array([HUB, FAR]))
	assert_eq(HyperspaceNav.way(hyperspace, NEAR + along * 60000.0, HUB), PackedVector3Array([HUB]), "straight along one beam")
	assert_eq(HyperspaceNav.way(hyperspace, FAR, NEAR), PackedVector3Array([HUB, NEAR]))


func test_a_place_on_a_beam_is_a_goal_like_a_beacon() -> void:
	var there := HUB.lerp(FAR, 0.5)
	assert_eq(HyperspaceNav.way(hyperspace, NEAR, there), PackedVector3Array([HUB, there]))
	assert_eq(HyperspaceNav.way(hyperspace, FAR, there), PackedVector3Array([there]))


func test_past_a_beacon_it_goes_on_without_turning_back_to_it() -> void:
	assert_eq(HyperspaceNav.way(hyperspace, HUB + Vector3(3000, 6000, 8000), FAR), PackedVector3Array([FAR]))


func test_off_every_beam_it_makes_for_the_nearest() -> void:
	assert_eq(HyperspaceNav.way(hyperspace, NEAR.lerp(HUB, 0.5) + Vector3.UP * 9000.0, FAR), PackedVector3Array([HUB, FAR]))


func test_to_a_place_on_no_beam_it_flies_straight() -> void:
	var nowhere := Vector3(0, 90000, 0)
	assert_eq(HyperspaceNav.way(hyperspace, NEAR, nowhere), PackedVector3Array([nowhere]))


func test_it_passes_a_beacon_clear_of_the_vortices_that_open_there() -> void:
	for ahead: Vector3 in [HUB.direction_to(NEAR), HUB.direction_to(FAR)]:
		var side_way := JumpDrive.upright_mouth(-ahead).x
		var at := HyperspaceNav.pass_point(HUB, ahead, NEAR, FAR)
		assert_almost_eq(at.distance_to(HUB), HyperspaceNav.PASS_ASIDE, 1.0)
		for leg: Vector3 in [NEAR, FAR]:
			for axis: Vector3 in [ahead, side_way]:
				var near := Geometry3D.get_closest_points_between_segments(at, leg, HUB - axis * 15000.0, HUB + axis * 15000.0)
				assert_gt(near[0].distance_to(near[1]), 2500.0, "past %s" % axis)


func test_the_sharper_the_turn_the_slower() -> void:
	assert_eq(HyperspaceNav.corner_speed(0.0, 10.0), INF)
	assert_lt(HyperspaceNav.corner_speed(PI / 2, 10.0), HyperspaceNav.corner_speed(PI / 6, 10.0))
	assert_lt(HyperspaceNav.corner_speed(PI / 2, 5.0), HyperspaceNav.corner_speed(PI / 2, 10.0), "weak engines")


# --- Whether there is one, and how long it takes -------------------------------------

func test_a_trip_takes_as_long_as_its_beams_not_the_straight_line() -> void:
	var from: SpaceObject = galaxy.zones.get_system("Near").get_node("ships/Gate")
	var to: SpaceObject = galaxy.zones.get_system("Far").get_node("ships/Gate")
	var hub: SpaceObject = galaxy.zones.get_system("Hub").get_node("ships/Gate")
	var straight := NpcTravel.CROSSING_TIME + NEAR.distance_to(FAR) / (hyperspace.speed_limit * BeamFlight.SPEED_SHARE)
	assert_gt(NpcTravel.seconds_between(galaxy, from, to), straight + 10.0)
	assert_lt(NpcTravel.seconds_between(galaxy, from, hub), NpcTravel.seconds_between(galaxy, from, to))


func test_a_system_no_beams_lead_to_cannot_be_reached() -> void:
	var near := galaxy.zones.get_system("Near")
	var far := galaxy.zones.get_system("Far")
	assert_true(NpcTravel.can_reach(galaxy, near, far))
	hyperspace.beams._beams = hyperspace.beams._beams.filter(func(b: Array) -> bool: return _beacon("Far") not in b)
	assert_false(NpcTravel.can_reach(galaxy, near, far))
	assert_true(NpcTravel.can_reach(galaxy, near, galaxy.zones.get_system("Hub")))


# --- Flying it ------------------------------------------------------------------------

## Flies [param id] from Near to Far, turning [param degrees] at Hub: never without a signal, Hub's
## gate left shut. [param escorted]: a Starfury keeps beside it.
func _cross(id: StringName, seconds: int, degrees := 70.0, escorted := false) -> void:
	var beyond := HUB + NEAR.direction_to(HUB).rotated(Vector3(0.3, 1, 0).normalized(), deg_to_rad(degrees)) * 110000.0
	galaxy.zones.get_system("Far").hyperspace_point = beyond
	_beacon("Far").place(Transform3D(Basis(), beyond))
	var along := NEAR.direction_to(HUB)
	var pilot := _npc(id, NEAR + along * 6000.0, along * 800.0)
	var ship_id := pilot.current_ship.ship_id
	_travel(pilot, "Far")
	var escort: Character = null
	var farthest := 0.0
	if escorted:
		escort = _npc(&"b5:aurora_starfury", pilot.current_ship.global_position + Vector3(0, 300, 0), along * 800.0)
		escort.ai_pilot.escort(pilot.current_ship, 0)
	var hub: JumpDrive = galaxy.zones.get_system("Hub").get_node("ships/Gate").get_component(JumpDrive)
	var tick := 100
	var weakest := 1.0
	var nearest := INF
	var opened := false
	while tick < 100 + 60 * seconds and _ship_in(galaxy.zones.get_system("Far"), ship_id) == null and _destroyed.is_empty():
		tick = await _run(60, tick)
		opened = opened or hub.target == TimedEffect.Target.OPEN
		var ship := _ship_in(hyperspace, ship_id)
		if ship and ship.rides.entry == null:
			ship.beam.sense()
			weakest = minf(weakest, ship.beam.strength)
			nearest = minf(nearest, ship.global_position.distance_to(HUB))
			if escort:
				farthest = maxf(farthest, ship.global_position.distance_to(escort.current_ship.global_position))
	gut.p("%s, %d degrees: %.0f s, weakest signal %.3f, passed Hub at %.0f m, escort at most %.0f m off" % [id, degrees, (tick - 100) / 60.0, weakest, nearest, farthest])
	assert_eq(_destroyed, [])
	assert_lt(farthest, EscortDuty.LEASH, "its escort kept up through the turn")
	assert_gt(weakest, 0.0, "never lost the beams")
	assert_gt(nearest, 2500.0, "clear of a vortex at Hub")
	assert_false(opened, "Hub's gate stayed shut")
	assert_not_null(_ship_in(galaxy.zones.get_system("Far"), ship_id), "arrived")


func test_a_starfury_flies_by_hub_to_far() -> void:
	await _cross(&"b5:aurora_starfury", 400)


func test_a_cargo_shuttle_flies_by_hub_to_far() -> void:
	await _cross(&"b5:ea_shuttle_cargo", 600)


func test_almost_straight_on_it_hardly_slows() -> void:
	await _cross(&"b5:ea_shuttle_cargo", 400, 8.0)


func test_a_hairpin_turn_stays_in_the_halo() -> void:
	await _cross(&"b5:ea_shuttle_cargo", 600, 150.0)


func test_an_escort_keeps_beside_a_shuttle_through_the_turn() -> void:
	await _cross(&"b5:ea_shuttle_cargo", 600, 70.0, true)


## The Sandbox's own turn at Sol, from Babylon 5 to Proxima and back: a shuttle sped up before it was
## back on the beam, and was 20 s without a signal 45 km past Sol (2026-12-31).
func test_the_turn_at_sol_never_loses_the_beam() -> void:
	var babylon_5 := HUB + Vector3(186000, 249000, -52000).normalized() * 110000.0
	var proxima := HUB + Vector3(-46400, -35500, -113200)
	for ends: Array in [[babylon_5, proxima], [proxima, babylon_5]]:
		await _turn_at_hub(ends[0], ends[1])


## A shuttle from [param from] by Hub toward [param to], until 80 km past Hub.
func _turn_at_hub(from: Vector3, to: Vector3) -> void:
	for pair: Array in [["Near", from], ["Far", to]]:
		_beacon(pair[0]).place(Transform3D(Basis(), pair[1]))
	var way := from.direction_to(HUB)
	var pilot := _npc(&"b5:ea_shuttle_cargo", HUB - way * 60000.0, way * 800.0)
	var ship := pilot.current_ship
	pilot.ai_pilot.follow_beam(to, 3000.0)
	var weakest := 1.0
	var tick := 100
	while tick < 100 + 60 * 300 and not (pilot.ai_pilot.beam_way(ship).dot(ship.global_position - HUB) > 80000.0):
		tick = await _run(60, tick)
		ship.beam.sense()
		weakest = minf(weakest, ship.beam.strength)
	gut.p("Turn at Sol: %.0f s, weakest signal %.4f" % [(tick - 100) / 60.0, weakest])
	assert_gt(weakest, 0.0)
	assert_lt(tick, 100 + 60 * 300, "went on")
	ship.free()


func test_an_escort_does_not_open_the_gate_its_leader_passes() -> void:
	var leader := _npc(&"b5:ea_shuttle_cargo", HUB + Vector3(-20000, 0, 0))
	var escort := _npc(&"b5:aurora_starfury", HUB + Vector3(-20000, 300, 0))
	leader.ai_pilot.follow_beam(FAR, 0.0)
	escort.ai_pilot.escort(leader.current_ship, 0)
	var hub := _beacon("Hub")
	assert_true(HyperspaceNav.passes_by(leader.current_ship, hub, 15000.0))
	assert_true(HyperspaceNav.passes_by(escort.current_ship, hub, 15000.0))
	assert_false(HyperspaceNav.passes_by(leader.current_ship, _beacon("Far"), 15000.0), "bound there")
	leader.ai_pilot.fly_to(HUB)
	assert_false(HyperspaceNav.passes_by(escort.current_ship, hub, 15000.0), "any other way of flying counts as arriving")


func test_after_a_fight_it_works_the_way_out_again_from_where_it_is() -> void:
	var pilot := _npc(&"b5:aurora_starfury", NEAR.lerp(HUB, 0.5))
	var ship := pilot.current_ship
	pilot.ai_pilot.follow_beam(FAR, 0.0)
	var flight: BeamFlight = pilot.ai_pilot._manoeuvre
	NetworkTime._tick = 100
	flight.steer(ship)
	assert_eq(flight.next(), HUB)
	ship.place(Transform3D(Basis(), HUB.lerp(FAR, 0.4)))  # Carried on past Hub.
	NetworkTime._tick = 100 + BeamFlight.INTERRUPTED + 1
	flight.steer(ship)
	assert_eq(flight.next(), FAR)


func test_a_player_the_ai_flies_passes_like_an_npc() -> void:
	var fury := Build.starfury(galaxy, hyperspace, side, HUB + Vector3(-20000, 0, 0))
	var player := Build.player(galaxy, fury, "Ivanova")
	player.ai_pilot.follow_beam(FAR, 0.0)
	assert_false(HyperspaceNav.passes_by(fury, _beacon("Hub"), 15000.0), "flying it themself")
	player.ai_flies = true
	assert_true(HyperspaceNav.passes_by(fury, _beacon("Hub"), 15000.0))


# --- Beside the beams (Raider carriers) -------------------------------------------

const ASIDE := 3300.0
const CLEAR := 18000.0


## Checks a way beside the beams from [param from] to [param to]: never too near Hub, and
## always where a beam or its beacon's halo is received.
func _check_beside(from: Vector3, to: Vector3) -> PackedVector3Array:
	var way := HyperspaceNav.way_beside(hyperspace, from, to, ASIDE, CLEAR)
	assert_eq(way[-1], to)
	var before := from
	for place in way:
		assert_gte(HUB.distance_to(Geometry3D.get_closest_point_to_segment(HUB, before, place)), CLEAR - 1.0)
		for i in 11:
			var at := before.lerp(place, i / 10.0)
			assert_true(hyperspace.beams.distance_from(at) < 3400.0 or at.distance_to(HUB) < 30_100.0, "%s" % at)
		before = place
	return way


func test_beside_the_beams_it_rounds_the_beacon() -> void:
	for degrees: int in [0, 25, 70, 110, 150]:
		_beacon("Far").place(Transform3D(Basis(), HUB + NEAR.direction_to(HUB).rotated(Vector3.UP, deg_to_rad(degrees)) * 110000.0))
		var far := _beacon("Far").global_position
		for up: Vector3 in [Vector3.UP, Vector3.DOWN]:
			_check_beside(HUB.move_toward(NEAR, 50000) + Vector3.UP * 3300, HUB.move_toward(far, 50000) + up * 3300)
	# Set off again while going round, as after a save.
	_check_beside(HUB + Vector3(0, 19000, 0), HUB.move_toward(_beacon("Far").global_position, 50000) + Vector3.UP * 3300)


func test_sent_elsewhere_near_a_beacon_it_neither_goes_to_it_nor_round_it() -> void:
	# As when it hides on its way: a place beside the same beam, further out or nearer.
	var up := Vector3.UP
	var place_at := func(row: Array, i: int) -> Vector3: return HUB.move_toward(FAR, row[i]) + up * row[i + 1]
	for row: Array in [[20000, 1900, 20000, 3570], [20000, 3300, 30000, 3300], [28000, 1900, 19000, 3570], [18500, 3300, 50000, 3300]]:
		var from: Vector3 = place_at.call(row, 0)
		var to: Vector3 = place_at.call(row, 2)
		var before := from
		var far := 0.0
		for place in HyperspaceNav.way_beside(hyperspace, from, to, ASIDE, CLEAR):
			assert_gte(HUB.distance_to(Geometry3D.get_closest_point_to_segment(HUB, before, place)), CLEAR - 1.0)
			far += before.distance_to(place)
			before = place
		assert_lt(far, from.distance_to(to) + 2000.0, "%s" % [row])


func test_between_two_beacons_near_each_other_it_does_not_turn_back() -> void:
	_beacon("Near").place(Transform3D(Basis(), HUB - Vector3(48000, 0, 0)))
	var from := HUB - Vector3(23000, 0, 0) + Vector3.UP * 1900
	for place in _check_beside(from, HUB.move_toward(FAR, 50000) + Vector3.UP * 3300):
		assert_gt(place.x, from.x - 1000.0, "never back toward Near")


func test_beside_one_beam_it_goes_along_it() -> void:
	var up := Vector3.UP
	var way := _check_beside(NEAR.move_toward(HUB, 45000) + up * 3300, NEAR.move_toward(HUB, 75000) + up * 3300)
	assert_eq(way.size(), 3)
	assert_almost_eq(hyperspace.beams.distance_from(way[0].lerp(way[1], 0.5)), ASIDE, 1.0)
	var near := NEAR.move_toward(HUB, 45000) + up * 3500
	assert_eq(HyperspaceNav.way_beside(hyperspace, near - up * 200, near, ASIDE, CLEAR), PackedVector3Array([near]), "near: straight")


func test_how_far_off_the_carriers_sensor_reads_a_signal() -> void:
	var off := TachyonBeams.off_at(0.25, 1.5)
	assert_almost_eq(off, 1909.0, 1.0)
	assert_almost_eq(TachyonBeams.strength_at(off, 1.5), 0.25, 0.001)
	assert_almost_eq(TachyonBeams.off_at(0.1, 1.5), 3307.0, 1.0)


func test_a_carrier_slides_round_a_beacon_to_its_next_place() -> void:
	var from := HUB.move_toward(NEAR, 50000) + Vector3.UP * 3300
	var to := HUB.move_toward(FAR, 50000) + Vector3.UP * 3300
	var pilot := _npc(&"b5:raider_carrier", from)
	var ship := pilot.current_ship
	# As its commander orders (CommanderProwl), flown by its own tree (KeepOffBeacons).
	galaxy.state.objectives.assign(Objective.Type.HOLD_STATION, 0, pilot.pilot_id, side.faction_id,
			{"anchor_ship_id": ship.ship_id, "system": String(hyperspace.name), "position": to}, "Keep the ship there")
	var along_beam := []  # The signal while on its way along a beam, clear of both ends of the leg.
	var nearest := INF
	var fastest := 0.0
	var weakest := 1.0
	var tick := 100
	while tick < 100 + 60 * 60 * 40 and ship.global_position.distance_to(to) > 300.0:
		NetworkTime._tick = tick
		await Ticks.run(300, tick, 30)
		tick += 300
		ship.beam.sense()
		var out := ship.global_position.distance_to(HUB)
		if out < 42000.0:  # Beyond, it waits at the edge of its reach, and a current may push it over.
			weakest = minf(weakest, ship.beam.strength)
		if out > 31000.0 and out < 41000.0:
			along_beam.append(TachyonBeams.strength_at(hyperspace.beams.distance_from(ship.global_position), 1.5))
		nearest = minf(nearest, out)
		fastest = maxf(fastest, ship.linear_velocity.length())
	gut.p("Signal along the beams %.2f to %.2f" % [along_beam.min(), along_beam.max()])
	assert_between(along_beam.min(), 0.085, 0.14)  # 0.092 to 0.133 in six other currents.
	assert_between(along_beam.max(), 0.085, 0.14)
	gut.p("Slid there in %.0f s, at most %.0f m/s, %.0f m from Hub, weakest signal %.3f" % [(tick - 100) / 60.0,
			fastest, nearest, weakest])
	assert_lt(ship.global_position.distance_to(to), 300.0)
	assert_gt(nearest, 17500.0, "its gate stays shut")
	assert_gt(weakest, 0.0)
