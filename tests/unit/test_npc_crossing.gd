extends GutTest
## NPC hyperspace travel, slice 3 (owner-approved plan, 2026-12-14): an NPC on a
## TRAVEL order that is in hyperspace follows the tachyon beam to its
## destination's beacon (AiPilot.follow_beam: toward the beacon's catalogue
## place, pushed back toward the beam's middle by what the server measures for
## its own ship, Ship.beam), while the currents push it off. It slows to hold in
## the calm zone near the beacon, waits there for the exit (a yellow entry at the
## beacon, which BeaconRoute opens), flies in, and completes the order in the
## destination system.

const Ticks := preload("res://tests/unit/ticks.gd")

## The two systems' places in hyperspace, 110 km apart (30 of them between the
## beacons' calms, with the full current), the way between them
## not along an axis.
const ORIGIN_POINT := Vector3(10000, 2000, -5000)
const DESTINATION_POINT := ORIGIN_POINT + Vector3(66000, 0, 88000)

var galaxy: Galaxy
var origin: System
var destination: System
var hyperspace: System
var gate: SpaceObject  # The destination's.
var drive: JumpDrive
var b5: Faction
var _saved_tick := 0
var _lost := []  # Ships destroyed during the test.


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_lost.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	b5 = galaxy.factions.create("Babylon 5")
	origin = _system("Origin", ORIGIN_POINT)
	destination = _system("Destination", DESTINATION_POINT)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	assert_gt(hyperspace.currents_rms, 0.0, "currents on")
	gate = destination.get_objects().filter(func(o: SpaceObject) -> bool: return o.name == "Gate")[0]
	drive = gate.get_component(JumpDrive)
	NavBeacons.place_all(galaxy)


func after_each() -> void:
	NetworkTime._tick = _saved_tick  # netfox doesn't run in tests: the tasks read this one.


func _system(title: String, point: Vector3) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)
	return s


## The way from the origin's beacon to the destination's.
func _way() -> Vector3:
	return (DESTINATION_POINT - ORIGIN_POINT).normalized()


## An NPC at the controls of a Starfury in hyperspace at [param at], moving at
## [param velocity].
func _npc(at: Vector3, velocity := Vector3.ZERO) -> Character:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.name = "Traveller"
	fighter.faction_id = b5.faction_id
	hyperspace.add_ship(fighter)
	fighter.place(Transform3D(Basis.looking_at(_way()), at))
	fighter.linear_velocity = velocity
	fighter.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	var pilot := fighter.spawn_crew(Character.pilot_data("Navigator", b5.faction_id, 1, galaxy.ids.next_pilot()))
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot), "at the helm")
	return pilot


## One just out of the origin's gate: 6 km along the beam and 1 km off it,
## riding out at 800 m/s, as the exit leaves ships.
func _just_arrived() -> Character:
	var off := _way().cross(Vector3.UP).normalized() * 1000.0
	return _npc(ORIGIN_POINT + _way() * 6000.0 + off, _way() * 800.0)


func _travel(pilot: Character) -> Objective:
	return galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, b5.faction_id,
			{"destination": "Destination"}, "Travel to Destination")


## Runs [param count] ticks from [param tick], keeping NetworkTime.tick in step.
func _run(count: int, tick: int, per_frame := 4, batch := 20) -> int:
	var done := 0
	while done < count:
		NetworkTime._tick = tick + done
		await Ticks.run(batch, tick + done, per_frame)
		done += batch
	NetworkTime._tick = tick + done
	return tick + done


## The ship with [param ship_id] in [param zone], or null.
func _ship_in(zone: System, ship_id: int) -> Ship:
	for s in zone.get_ships():
		if s.ship_id == ship_id and not s.is_queued_for_deletion():
			return s
	return null


## How far [param at] is from the beam's middle (the line between the beacons).
func _off_beam(at: Vector3) -> float:
	return at.distance_to(Geometry3D.get_closest_point_to_segment(at, ORIGIN_POINT, DESTINATION_POINT))


# Steering (BeamFlight.wanted_velocity) ----------------------------------------------

const BRAKE := 11.0
const LIMIT := 1500.0


func test_on_the_beam_it_flies_straight_for_the_beacon_under_the_limit() -> void:
	var w := BeamFlight.wanted_velocity(Vector3(0, 0, -200000), 3000.0, LIMIT, BRAKE, 1.0, Vector3.ZERO)
	assert_almost_eq(w.normalized(), Vector3.FORWARD, Vector3.ONE * 1e-6)
	assert_lt(w.length(), LIMIT, "room under the limit to correct")
	assert_gt(w.length(), LIMIT * 0.8, "near the limit")


func test_off_the_beam_it_is_pushed_back_sideways() -> void:
	var to_beacon := Vector3(0, 0, -200000)
	var half := BeamFlight.wanted_velocity(to_beacon, 3000.0, LIMIT, BRAKE, 0.5, Vector3.RIGHT)
	var faint := BeamFlight.wanted_velocity(to_beacon, 3000.0, LIMIT, BRAKE, 0.1, Vector3.RIGHT)
	assert_gt(half.x, 0.0, "toward the beam's middle")
	assert_gt(faint.x, half.x, "harder the weaker the signal")
	var slanted := BeamFlight.wanted_velocity(to_beacon, 3000.0, LIMIT, BRAKE, 0.5, Vector3(1, 0, -1).normalized())
	var straight := BeamFlight.wanted_velocity(to_beacon, 3000.0, LIMIT, BRAKE, 0.5, Vector3.ZERO)
	assert_almost_eq(slanted.z, straight.z, 0.01, "sideways only: the speed along the way is the beacon's")


func test_with_no_signal_it_still_makes_for_the_beam_to_its_beacon() -> void:
	# A gate's exit points down the beam to the nearest beacon: a ship bound for another
	# starts off its own beam (2026-12-28: cargo shuttles flew 17 km off it and got lost).
	var way := ORIGIN_POINT.direction_to(DESTINATION_POINT)
	var aside := way.cross(Vector3.UP).normalized()
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	hyperspace.add_ship(ship)
	ship.place(Transform3D(Basis(), ORIGIN_POINT + way * 20000.0 + aside * 10000.0))
	ship.sensor = ship.sensor.duplicate()
	ship.sensor.tachyon_sensitive = 0.0  # Near a beacon any other would read the beam.
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)
	var beams := hyperspace.beams
	assert_almost_eq(beams.nearest_point_toward(DESTINATION_POINT, ship.global_position),
			ORIGIN_POINT + way * 20000.0, Vector3.ONE * 0.01)
	assert_almost_eq(beams.nearest_point_toward(ORIGIN_POINT + way * 30000.0, ship.global_position),
			ORIGIN_POINT + way * 20000.0, Vector3.ONE * 0.01, "to a place on the beam too")
	assert_false(beams.nearest_point_toward(ORIGIN_POINT + aside * 5000.0, ship.global_position).is_finite(),
			"no beam leads there")
	# Already as fast as it wants straight for the beacon: only the push is left to do.
	ship.linear_velocity = BeamFlight.wanted_velocity(DESTINATION_POINT - ship.global_position, 3000.0, LIMIT,
			BeamFlight.brake_for(Steering.accelerations(ship)), 1.0, Vector3.ZERO)
	var push := ship.global_basis * BeamFlight.new(DESTINATION_POINT, 3000.0).steer(ship)[0]
	assert_lt(push.dot(aside), 0.0, "sideways, back to the beam")


func test_it_slows_to_stop_short_of_the_beacon() -> void:
	var near := BeamFlight.wanted_velocity(Vector3(0, 0, -5000), 3000.0, LIMIT, BRAKE, 1.0, Vector3.ZERO)
	assert_lt(near.length(), sqrt(2.0 * BRAKE * 2000.0) + 0.01, "it can still stop 3 km short")
	var there := BeamFlight.wanted_velocity(Vector3(0, 0, -2900), 3000.0, LIMIT, BRAKE, 1.0, Vector3.ZERO)
	assert_almost_eq(there.length(), 0.0, 0.01)


# The travel tree --------------------------------------------------------------

func test_the_crossing_leg_follows_the_beam_waits_and_goes_out() -> void:
	var tree: BehaviorTree = load("res://ai/trees/travel.tres")
	var legs: BTTask = tree.root_task
	var crossing: BTTask = legs.get_child(2)
	var scripts := []
	for i in crossing.get_child_count():
		scripts.append(crossing.get_child(i).get_script())
	assert_eq(scripts, [load("res://ai/tasks/travel/in_hyperspace.gd"), load("res://ai/tasks/travel/follow_beam.gd"),
			load("res://ai/tasks/travel/hold_near_beacon.gd"), load("res://ai/tasks/travel/gather_escorts.gd"),
			load("res://ai/tasks/travel/await_exit_vortex.gd"), load("res://ai/tasks/travel/enter_vortex.gd")])
	assert_true(crossing.get_child(5).get("exit"), "the exit's entry, not the origin gate's")


# Crossing ---------------------------------------------------------------------

func test_an_npc_crosses_to_its_destination() -> void:
	var pilot := _just_arrived()
	var id := pilot.current_ship.ship_id
	var order := _travel(pilot)
	var tick := 100
	var worst := 0.0  # Farthest off the beam's middle on the way.
	var pushed := 0.0  # Largest current met.
	var at_calm := INF  # How far off the beam's middle it was where the gate opens for it.
	while tick < 100 + 60 * 300 and _ship_in(destination, id) == null and _lost.is_empty():
		tick = await _run(60, tick)
		var ship := _ship_in(hyperspace, id)
		if ship and ship.rides.entry == null:
			worst = maxf(worst, _off_beam(ship.global_position))
			pushed = maxf(pushed, hyperspace.current_at(ship.global_position, ship.seconds_for(tick)).length())
			if at_calm == INF and ship.global_position.distance_to(DESTINATION_POINT) < 15000.0:
				at_calm = _off_beam(ship.global_position)
	gut.p("Crossed in %.0f s, at most %.0f m off the beam (%.0f m at 15 km), currents up to %.0f m/s"
			% [(tick - 100) / 60.0, worst, at_calm, pushed])
	assert_eq(_lost, [], "never touched a vortex")
	assert_not_null(_ship_in(destination, id), "in the destination system")
	assert_gt(pushed, 20.0, "the currents pushed it")
	assert_lt(worst, 3000.0, "never lost the beam's signal")
	assert_lt(at_calm, 150.0, "brought back from 1 km off to the beam's middle")
	tick = await _run(60 * 5, tick)
	assert_eq(order.state, Objective.State.COMPLETED, "the order is done")


func test_with_the_exit_gate_recharging_it_holds_then_goes_through() -> void:
	# The destination's gate closed just before: it is ready again only after
	# the NPC has reached the calm zone.
	drive.recharge_seconds += 60.0  # Longer than the way there.
	assert_true(drive.open(0))
	assert_true(drive.close(30))
	var pilot := _just_arrived()
	var id := pilot.current_ship.ship_id
	_travel(pilot)
	var tick := 100
	var held := false  # Seen slow in the calm zone while the gate was recharging.
	while tick < 100 + 60 * 400 and _ship_in(destination, id) == null and _lost.is_empty():
		tick = await _run(60, tick)
		var ship := _ship_in(hyperspace, id)
		if ship and drive.recharge_left(tick) > 0 \
				and ship.global_position.distance_to(DESTINATION_POINT) < HyperspaceCurrents.CALM_WITHIN \
				and ship.linear_velocity.length() < 20.0:
			held = true
	assert_true(held, "held near the beacon while the gate recharged")
	assert_eq(_lost, [])
	assert_not_null(_ship_in(destination, id), "went through once it opened")


## The gate opening for a ship on its other side puts its blue exit over the beacon: a
## pilot waiting on the beam was in the vortex, and destroyed as it closed.
func test_waiting_at_the_beacon_it_is_clear_of_ships_coming_the_other_way() -> void:
	assert_true(drive.open(0) and drive.close(30))  # Recharging as it arrives.
	var pilot := _npc(DESTINATION_POINT - _way() * 14000.0, _way() * 200.0)
	var id := pilot.current_ship.ship_id
	_travel(pilot)
	var tick := 100
	var other_way := false
	while tick < 60 * 400 and _ship_in(destination, id) == null and _lost.is_empty():
		if not other_way and drive.recharge_left(tick) <= 60:
			other_way = true
			drive.recharge_seconds = 1.0  # Now, before it opens for the one waiting.
			assert_true(drive.open(tick), "opened for a ship leaving the destination")
		tick = await _run(20, tick, 10)
	assert_true(other_way)
	assert_eq(_lost, [], "outside the exit's vortex")
	assert_not_null(_ship_in(destination, id), "through once it opened for it")


## Never beyond 10 km of the beacon, it counts as arriving only once it asks. An exit
## already open for another ship would close on it, that other one gone in.
func test_an_exit_open_for_another_ship_is_asked_for_too() -> void:
	var route := NpcTravel.beacon_route(galaxy, "Destination")
	var other := _npc(DESTINATION_POINT - _way() * 4000.0)
	route.ask_for_exit(other.current_ship)
	var tick := 100
	while tick < 60 * 30 and not NpcTravel.point_open(NpcTravel.exit_vortex(galaxy, "Destination"), tick):
		tick = await _run(20, tick)
	var pilot := _npc(NpcTravel.exit_hold(galaxy, "Destination", other.current_ship))
	var ship := pilot.current_ship
	_travel(pilot)
	other.current_ship.queue_free()
	var asked := false
	while not asked and is_instance_valid(ship) and NpcTravel.point_open(NpcTravel.exit_vortex(galaxy, "Destination"), tick):
		tick = await _run(5, tick)
		asked = is_instance_valid(ship) and route._away.has(ship.get_instance_id())
	assert_true(asked, "asked while it was open")


func test_an_order_cancelled_mid_crossing_stops_it_in_hyperspace() -> void:
	var pilot := _just_arrived()
	var ship := pilot.current_ship
	var order := _travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 120 and ship.global_position.distance_to(ORIGIN_POINT) < 15000.0:
		tick = await _run(20, tick)
	assert_gt(ship.linear_velocity.length(), 200.0, "under way")
	var cancelled_at := ship.global_position
	var speed := ship.linear_velocity.length()
	galaxy.state.objectives.cancel(order.id)
	tick = await _run(60 * 40, tick)
	assert_eq(_lost, [])
	assert_true(is_instance_valid(ship) and _ship_in(hyperspace, ship.ship_id) == ship, "still in hyperspace")
	assert_lt(ship.linear_velocity.length(), 5.0, "stopped, not drifting on (no autobreak here)")
	# Turned and braking on its main engines, with room for the turn: well under
	# the stop planned on reverse thrust (v² / 2 x 11.4 m/s², 52 km from 1.1 km/s).
	var main := Steering.accelerations(ship).forward as float
	assert_lt(ship.global_position.distance_to(cancelled_at), speed * speed / (2.0 * main * 0.6),
			"braking hard, not planning a long stop")
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "short of the beacon's range: no exit")


func test_a_ship_flying_up_without_asking_still_gets_the_exit() -> void:
	# A player's ship, as before this slice: coming in from beyond 10 km is
	# enough. No one aboard: nothing flies it but its own momentum.
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	hyperspace.add_ship(ship)
	ship.place(Transform3D(Basis.looking_at(_way()), DESTINATION_POINT - _way() * 16000.0))
	ship.linear_velocity = _way() * 300.0
	var tick := 100
	while tick < 100 + 60 * 30 and drive.target != TimedEffect.Target.OPEN:
		tick = await _run(20, tick)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "opened for it")
	assert_true(drive.is_inbound())


## #93: a cargo shuttle still sliding to its place as the exit opened turned its main engines on
## the slide, slowly, and swung across the axis for 98 s, holding the exit open for 130.
func test_a_shuttle_sliding_as_the_exit_opens_goes_straight_in() -> void:
	var shuttle: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	shuttle.ship_id = galaxy.ids.next_ship()
	shuttle.faction_id = b5.faction_id
	hyperspace.add_ship(shuttle)
	var out := _way().cross(Vector3.UP).normalized()
	shuttle.place(Transform3D(Basis.looking_at(-out), DESTINATION_POINT + out * 3200.0))
	shuttle.linear_velocity = _way() * 59.0 - out * 30.0
	shuttle.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	var pilot := shuttle.spawn_crew(Character.pilot_data("Trader", b5.faction_id, 1, galaxy.ids.next_pilot()))
	if pilot.current_console == null:
		ShipLaunch.helm_console(shuttle).occupy(pilot)
	var id := shuttle.ship_id
	_travel(pilot)
	var tick := 100
	var open_at := -1
	while tick < 60 * 150 and _ship_in(destination, id) == null and _lost.is_empty():
		tick = await _run(20, tick, 10)
		if open_at < 0 and NpcTravel.point_open(NpcTravel.exit_vortex(galaxy, "Destination"), tick) == true:
			open_at = tick
	assert_eq(_lost, [])
	assert_not_null(_ship_in(destination, id), "through")
	assert_lt((tick - open_at) / 60.0, 35.0, "seconds from the exit open to through")


# Threading the exit's entry ---------------------------------------------------

func test_stopping_short_of_the_exit_holds_where_it_is() -> void:
	# The exit's entry was made by a gate in another system: no holding at a
	# point beside that gate.
	var pilot := _npc(DESTINATION_POINT - _way() * 4000.0)
	var route := NpcTravel.beacon_route(galaxy, "Destination")
	route.ask_for_exit(pilot.current_ship)
	var tick := 100
	while tick < 100 + 60 * 20 and NpcTravel.exit_vortex(galaxy, "Destination") == null:
		tick = await _run(20, tick)
	var entry := NpcTravel.exit_vortex(galaxy, "Destination")
	assert_not_null(entry, "the exit's entry opened")
	pilot.ai_pilot.thread_vortex(entry)
	pilot.ai_pilot.stop_threading(pilot.current_ship)
	assert_lt(pilot.ai_pilot.current_target().distance_to(pilot.current_ship.global_position), 1.0,
			"holds where it is")


## A raid follows its prey out of the gate (AiPilot.charge_vortex): hidden where no gate opens for it,
## off to the side of the beam, three fighters set off as the exit is open for the prey.
func test_raiders_charge_out_by_the_exit_their_prey_opened() -> void:
	var range_m := NpcTravel.beacon_route(galaxy, "Destination").arrival_range
	var prey: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	prey.ship_id = galaxy.ids.next_ship()
	prey.faction_id = b5.faction_id
	hyperspace.add_ship(prey)
	prey.place(Transform3D(Basis.looking_at(_way()), DESTINATION_POINT - _way() * (range_m + 4000.0)))
	prey.linear_velocity = _way() * 350.0
	var trader := prey.spawn_crew(Character.pilot_data("Trader", b5.faction_id, 1, galaxy.ids.next_pilot()))
	(prey.get_node("Consoles/ConsoleHelm") as Console).occupy(trader)
	_travel(trader)
	var ids: Array[int] = [prey.ship_id]
	var raiders: Array[Ship] = []
	var aside := _way().cross(Vector3.UP).normalized()
	prey.destroyed.connect(func(_o: SpaceObject) -> void: _lost.append("prey"))
	for i in 3:
		var ship: Ship = Content.instantiate(&"b5:raider_fighter")
		ship.ship_id = galaxy.ids.next_ship()
		ship.faction_id = b5.faction_id
		hyperspace.add_ship(ship)
		var out := (-_way() * 2.0 + aside * 2.0 + Vector3.UP * 0.1 * i).normalized() * (range_m + 1000.0)
		ship.place(Transform3D(Basis.looking_at(-out), DESTINATION_POINT + out))
		ship.destroyed.connect(func(_o: SpaceObject) -> void: _lost.append("raider"))
		var pilot := ship.spawn_crew(Character.pilot_data("Raider", b5.faction_id, 1, galaxy.ids.next_pilot()))
		(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
		raiders.append(ship)
		ids.append(ship.ship_id)
	var tick := 100
	var open_at := -1
	var crossed := {}
	var nearest := INF
	while tick < 60 * 120 and not ids.all(func(id: int) -> bool: return _ship_in(destination, id) != null) and _lost.is_empty():
		tick = await _run(2, tick, 2, 2)
		var exit := NpcTravel.exit_vortex(galaxy, "Destination")
		if open_at < 0 and NpcTravel.point_open(exit, tick) == true:
			open_at = tick
			for ship in raiders:
				(ship.get_crew()[0] as Character).ai_pilot.charge_vortex(exit)
		var there := ids.map(func(id: int) -> Ship: return _ship_in(hyperspace, id))
		for i in there.size():
			var ship: Ship = there[i]
			if ship and ship.rides.entry and not crossed.has(i):
				crossed[i] = true
				gut.p("MEAS %s crosses %.1f s after it opened, %.0f m/s" % ["prey" if i == 0 else "raider %d" % i,
						(tick - open_at) / 60.0, ship.rides.entry.entry_speed()])
				if i > 0:
					assert_gt(ship.rides.entry.entry_speed(), 500.0, "raider %d at speed" % i)
			for j in i:
				if ship and there[j]:
					nearest = minf(nearest, ship.global_position.distance_to(there[j].global_position))
	gut.p("MEAS nearest two came: %.0f m" % nearest)
	assert_eq(_lost, [])
	for id in ids:
		assert_not_null(_ship_in(destination, id), "through, by the one opening")


## Nobody holds the exit open for a raider whose prey has gone: coming from further out than gates open
## for, it does so itself once it is in that range.
func test_an_exit_stays_open_for_a_raider_charging_after_its_prey_has_gone() -> void:
	var route := NpcTravel.beacon_route(galaxy, "Destination")
	var ship: Ship = Content.instantiate(&"b5:raider_fighter")
	ship.ship_id = galaxy.ids.next_ship()
	ship.faction_id = b5.faction_id
	hyperspace.add_ship(ship)
	var out := -_way() * (route.arrival_range + 1000.0)
	ship.place(Transform3D(Basis.looking_at(-out), DESTINATION_POINT + out))
	ship.destroyed.connect(func(_o: SpaceObject) -> void: _lost.append("raider"))
	var pilot := ship.spawn_crew(Character.pilot_data("Raider", b5.faction_id, 1, galaxy.ids.next_pilot()))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	var id := ship.ship_id
	assert_true(drive.open_from_hyperspace(100, Transform3D(JumpDrive.upright_mouth(-out), DESTINATION_POINT)))
	var tick := 100
	while tick < 60 * 20 and NpcTravel.point_open(NpcTravel.exit_vortex(galaxy, "Destination"), tick) != true:
		tick = await _run(2, tick, 2, 2)
	tick = await _run(60 * 10, tick)  # Ten of the thirty seconds it waits for nobody are gone.
	pilot.ai_pilot.charge_vortex(NpcTravel.exit_vortex(galaxy, "Destination"))
	while tick < 60 * 90 and _ship_in(destination, id) == null and _lost.is_empty():
		tick = await _run(20, tick)
	assert_eq(_lost, [])
	assert_not_null(_ship_in(destination, id), "through")
