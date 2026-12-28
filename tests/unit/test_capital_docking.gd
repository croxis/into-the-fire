extends GutTest
## Capital docking (owner, 2026-12-20): a capital ship cleared for a station's
## CapitalDock comes in lined up and slow, is held there with its engines off,
## stays in the world and moves with the station, crews cross, it is repaired;
## asked to leave, its crew come back and it is backed out and set free.

const Ticks := preload("res://tests/unit/ticks.gd")
const DT := 1.0 / 60.0

var galaxy: Galaxy
var system: System
var ea: Faction
var b5: Ship
var dock: CapitalDock


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	(b5.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	dock = b5.get_node("CapitalDock")


func after_each() -> void:
	NetworkTime._tick = 0


## A Hyperion with a pilot at the helm, its port [param off] m out of [param at],
## lined up but for [param turned] degrees, moving with the station.
func _hyperion(at: CapitalDock, off: float, turned := 0.0) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	var pilot := ship.spawn_crew(Character.pilot_data("Helm %d" % ship.ship_id, ea.faction_id, 0,
			galaxy.ids.next_pilot()))
	var helm := ship.get_node("Consoles/Helm") as Console
	helm.min_rank = 0
	assert_eq(helm.take(pilot), "", "at the helm")
	var facing := Basis(at.global_basis.orthonormalized().y, PI + deg_to_rad(turned)) \
			* at.global_basis.orthonormalized()
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, at.global_position + at.out() * off - facing * port))
	ship.linear_velocity = at.station().motion_velocity()
	return ship


## Cleared for [param at] and touching it, docked after a few ticks.
func _docked(at: CapitalDock) -> Ship:
	var ship := _hyperion(at, 30.0)
	at.station().deck.request_dock(ship)
	await Ticks.run(40)
	return ship


## How far [param ship]'s port is from [param at], and how far off facing it.
func _gap(ship: Ship, at: CapitalDock) -> float:
	return ship.docking.global_position.distance_to(at.global_position)


func test_docks_are_lanes_for_capitals_only() -> void:
	assert_eq(b5.deck.capital_docks(), [dock] as Array[Area3D])
	assert_does_not_have(b5.deck.lanes(), dock)
	var ship := _hyperion(dock, 3000.0)
	assert_eq(DockingPolicy.request_refusal(b5, ship), "")
	b5.deck.request_dock(ship)
	b5.deck.update(1)
	assert_eq(b5.deck.cleared_lane(ship), dock)


func test_a_waiting_capital_does_not_hold_up_a_fighter() -> void:
	b5.deck.request_dock(_hyperion(dock, 3000.0))
	var second := _hyperion(dock, 5000.0)
	b5.deck.request_dock(second)
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = ea.faction_id
	fighter.place(Transform3D(Basis(), dock.global_position + dock.out() * 9000.0))
	b5.deck.request_dock(fighter)
	b5.deck.update(1)
	assert_null(b5.deck.cleared_lane(second), "the one dock is taken")
	assert_not_null(b5.deck.cleared_lane(fighter), "the bay is not")
	assert_eq(b5.deck.status_of(second).get("ahead"), 1, "the capital docking now, not the fighter")


func test_a_near_fighter_does_not_take_a_far_capitals_dock() -> void:
	var capital := _hyperion(dock, 25000.0)
	b5.deck.request_dock(capital)
	assert_eq(b5.deck.cleared_lane(capital), dock)
	for i in 2:  # One gets the bay, one waits.
		var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
		fighter.ship_id = galaxy.ids.next_ship()
		system.add_ship(fighter)
		fighter.faction_id = ea.faction_id
		fighter.place(Transform3D(Basis(), dock.global_position + dock.out() * (1000.0 + 500.0 * i)))
		b5.deck.request_dock(fighter)
	assert_eq(b5.deck.cleared_lane(capital), dock)
	var near := _hyperion(dock, 3000.0)
	assert_eq(b5.deck.request_dock(near), dock, "a near capital does")


func test_it_docks_and_stays_in_the_world_moving_with_the_station() -> void:
	var ship := await _docked(dock)
	assert_true(ship.is_docked())
	assert_true(CapitalDocking.joined(ship, b5))
	assert_false(ship.is_queued_for_deletion(), "never brought aboard")
	assert_eq(ship.get_crew().size(), 1, "its crew stay aboard it")
	await Ticks.run(500, 40, 4)
	assert_almost_eq(_gap(ship, dock), 0.0, 0.05, "its port is at the dock while the station rides on")
	assert_almost_eq(ship.docking.angle_to(dock), 0.0, 0.01)
	# The station's velocity is read by the clock: at the start of the last step flown.
	NetworkTime._tick = 539 - 539 % system.step_ticks
	assert_almost_eq(ship.motion_velocity(), b5.motion_velocity(), Vector3.ONE * 0.01)


func test_not_without_a_clearance() -> void:
	var ship := _hyperion(dock, 30.0)
	await Ticks.run(40)
	assert_false(ship.is_docked(), "not cleared")


func test_not_crooked() -> void:
	var crooked := _hyperion(dock, 20.0, 25.0)
	b5.deck.request_dock(crooked)
	b5.deck.update(1)
	assert_string_contains(DockingPolicy.try_dock(b5, crooked, dock), "not lined up")
	assert_false(crooked.is_docked())


func test_not_off_the_centre_line() -> void:
	# A hull sliding past touches the dock with its flank (seen at Io, 94 m off).
	var ship := _hyperion(dock, 20.0)
	b5.deck.request_dock(ship)
	b5.deck.update(1)
	ship.place(ship.global_transform.translated(dock.global_basis.x.normalized() * 60.0))
	assert_string_contains(DockingPolicy.try_dock(b5, ship, dock), "off the centre line (60 m")
	assert_false(ship.is_docked())
	ship.place(ship.global_transform.translated(dock.global_basis.x.normalized() * -30.0))
	assert_eq(DockingPolicy.try_dock(b5, ship, dock), "", "30 m off is near enough")


func test_not_too_fast() -> void:
	var ship := _hyperion(dock, 30.0)
	b5.deck.request_dock(ship)
	b5.deck.update(1)
	ship.linear_velocity = b5.motion_velocity() - dock.out() * 200.0
	assert_ne(DockingPolicy.try_dock(b5, ship, dock), "")
	assert_false(ship.is_docked())


func test_a_docked_ship_has_no_engines() -> void:
	var ship := await _docked(dock)
	var engines: Node3D = ship.get_node("Engines")
	engines.request_thrust(Vector3.FORWARD, Vector3.ONE)
	assert_true(engines.thrusters.any(func(t: Node) -> bool: return t.power > 0), "asked for thrust")
	await Ticks.run(1, 40)
	assert_true(ship.freeze, "held")
	assert_true(engines.thrusters.all(func(t: Node) -> bool: return t.power == 0), "and none fires")


func test_the_pull_in_has_no_jump() -> void:
	var ship := await _docked(dock)
	var docking := ship.docking
	assert_almost_eq(docking.in_dock(docking._since).origin, docking._caught.origin, Vector3.ONE * 0.001)
	var before := docking.in_dock(docking._since)
	for i in range(1, 700):
		var now := docking.in_dock(docking._since + i)
		if before.origin.distance_to(now.origin) > 1.0:
			fail_test("jumped %f m at tick %d" % [before.origin.distance_to(now.origin), i])
			return
		before = now
	pass_test("smooth")


func test_crew_cross_and_come_back_to_their_seat_when_it_leaves() -> void:
	var ship := await _docked(dock)
	var pilot := ship.get_crew()[0]
	var id := pilot.pilot_id
	assert_eq(ship.docking.cross(pilot), "")
	await Ticks.run(2, 40)
	var ashore := b5.get_crew().filter(func(c: Character) -> bool: return c.pilot_id == id)
	assert_eq(ashore.size(), 1, "aboard the station")
	assert_eq(ship.get_crew().size(), 0)
	assert_eq(ship.docking.depart(), "")
	await Ticks.run(2, 42)
	assert_eq(ship.get_crew().size(), 1, "back aboard")
	if ship.get_crew().size() == 1:
		assert_eq(ship.get_crew()[0].pilot_id, id)
		assert_eq(ship.get_crew()[0].current_console, ship.get_node("Consoles/Helm"))


func test_a_stranger_cannot_cross() -> void:
	var ship := await _docked(dock)
	var other := _hyperion(dock, 3000.0)
	assert_eq(ship.docking.cross(other.get_crew()[0]), "not aboard")


func test_leaving_backs_it_out_then_gives_it_its_engines() -> void:
	var ship := await _docked(dock)
	await Ticks.run(500, 40, 4)
	NetworkTime._tick = 540
	ship.docking.depart()
	assert_ne(ship.docking.cross(ship.get_crew()[0]), "", "no crossing now")
	await Ticks.run(300, 540, 4)
	assert_true(ship.is_docked(), "still held on the way out")
	assert_gt(_gap(ship, dock), 20.0)
	await Ticks.run(400, 840, 4)
	NetworkTime._tick = 1239  # The last tick flown: the station's velocity is read by the clock.
	assert_false(ship.is_docked())
	assert_false(ship.freeze)
	assert_gt(_gap(ship, dock), CapitalDocking.CLEAR_DISTANCE - 1.0)
	assert_almost_eq((ship.linear_velocity - b5.motion_velocity()).length(), CapitalDocking.LEAVE_SPEED, 1.0,
			"drifting out")


func test_it_is_not_repaired_without_parts() -> void:
	var ship := await _docked(dock)
	ship.health = ship.max_health / 2
	await Ticks.run(120, 40, 4)
	assert_eq(ship.health, ship.max_health / 2, "the station has none")


func test_it_is_repaired_with_the_stations_parts() -> void:
	b5.cargo.add(&"b5:machined_parts", 100)
	var ship := await _docked(dock)
	ship.health = ship.max_health / 2
	await Ticks.run(120, 40, 4)
	assert_gt(ship.health, ship.max_health / 2)
	assert_lte(ship.health, ship.max_health)
	assert_lt(b5.cargo.units(&"b5:machined_parts"), 100)


func test_a_lost_station_lets_it_go() -> void:
	var ship := await _docked(dock)
	var velocity := ship.motion_velocity()
	b5.queue_free()
	await get_tree().process_frame
	await Ticks.run(2, 40)
	assert_false(ship.is_docked())
	assert_false(ship.freeze)
	assert_almost_eq(ship.linear_velocity, velocity, Vector3.ONE * 0.5)


func test_clients_get_the_docking() -> void:
	var ship := await _docked(dock)
	var state: Variant = ship.docking.get_state()
	var other := CapitalDocking.new()
	autofree(other)
	other.apply_state(state)
	assert_true(other.is_docked())
	assert_eq(other.get_state(), state)
	other.apply_state([])
	assert_false(other.is_docked())


func test_it_glides_in_from_far_out_and_docks() -> void:
	var ship := _hyperion(dock, 700.0)
	b5.deck.request_dock(ship)
	ship.linear_velocity = b5.motion_velocity() - dock.out() * 25.0
	for i in 40:
		await Ticks.run(60, i * 60, 4)
		if ship.is_docked():
			break
	assert_true(ship.is_docked(), "%f m short" % _gap(ship, dock))
	assert_lt(_gap(ship, dock), 100.0, "caught at the dock, not before")


func test_the_pilots_client_holds_its_ship_at_the_dock_itself() -> void:
	# Held on the server's states instead, it would trail the station by the lag.
	var ship := await _docked(dock)
	await Ticks.run(1, 40)
	var client := SceneMultiplayer.new()
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = peer
	get_tree().set_multiplayer(client, ship.get_path())
	ship.prediction_forced = true
	var server_place := ship.global_transform
	ship.docking.apply_state(ship.docking.get_state())
	ship.place(Transform3D(Basis(), server_place.origin + Vector3(500, 0, 0)))  # Somewhere it isn't.
	ship.docking.hold(40)
	var there := ship.global_transform
	var held := ship.held_by_local_arm
	ship.docking.apply_state([])  # The server let it go.
	ship.docking.hold(41)
	var let_go := not ship.held_by_local_arm
	ship.prediction_forced = false
	get_tree().set_multiplayer(null, ship.get_path())
	peer.close()
	assert_almost_eq(there.origin, server_place.origin, Vector3.ONE * 0.05, "where the server has it")
	assert_true(held, "not put back by the server's states")
	assert_true(let_go, "until it is free")


func test_it_can_be_lined_up_from_beside_the_way_in_and_docks() -> void:
	# Off to the side and 20 degrees off, flown at the helm by a simple pilot: turn
	# onto the dock's axis, slide onto it, go in at up to 20 m/s.
	var ship := _hyperion(dock, 900.0, 20.0)
	var console := ship.get_node("Consoles/Helm") as Console
	var npc := ship.get_crew()[0]
	console.vacate(npc)
	npc.free()  # Else it takes the helm back.
	var helm := console.get_capability(HelmCapability) as HelmCapability
	ship.place(ship.global_transform.translated(dock.global_basis.x.normalized() * 150.0))
	b5.deck.request_dock(ship)
	const STEP := 12
	for i in 1000:
		NetworkTime._tick = i * STEP  # What motion_velocity goes by: the station's orbit bends.
		var frame := ship.global_basis.orthonormalized()
		var port := dock.global_transform.orthonormalized().affine_inverse() * ship.docking.global_position
		var moving := dock.global_basis.orthonormalized().inverse() * (ship.linear_velocity - b5.motion_velocity())
		var aside := Vector2(port.x, port.y)
		# In the dock's frame: sideways onto the axis; in only once on it and lined up.
		var ready := aside.length() < 10.0 and ship.docking.angle_to(dock) < 3.0
		var wanted := Vector3(-port.x * 0.05, -port.y * 0.05, 20.0 if ready else 0.0).limit_length(20.0)
		var push := frame.inverse() * (dock.global_basis.orthonormalized() * (wanted - moving))
		helm.throttle = (push * 0.5).clamp(-Vector3.ONE, Vector3.ONE)
		helm.throttle.z = maxf(helm.throttle.z, -0.1)  # The main engines, gently.
		var off := frame.inverse() * (-dock.out())  # Straight in, as the ship sees it.
		var turn := Vector3.FORWARD.cross(off)
		helm.input_rotation_throttle = (turn * 4.0 - ship.local_angular_velocity * 60.0).clamp(-Vector3.ONE, Vector3.ONE)
		await Ticks.run(STEP, i * STEP, STEP)
		if ship.is_docked():
			break
	NetworkTime._tick = 0
	assert_true(ship.is_docked(), "%f m short, %f degrees off" % [_gap(ship, dock), ship.docking.angle_to(dock)])
