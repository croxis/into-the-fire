extends GutTest
## Going into a yellow entry vortex (hyperspace slice 1c, owner 2026-12-05):
## a ship crossing its mouth loses control and is sucked in to the transition
## on a fixed path (EntryRide), a function of the tick and its state at the
## mouth, so the pilot's client places its own ship exactly as the server does.
## Seen from outside, each ship keeps its place in the narrowing cone (ships
## entering together never meet); from inside, the vortex is a tunnel and the
## path in it is parallel: the nose turns to point along the axis. An angled
## entry eases onto its path over the first 0.5 s. The ride takes 2 s, and the
## speed the ship crossed the mouth at is the speed it leaves the blue exit at.

const DT := 1.0 / 60.0
const TICKS := 120  # 2.0 s.
const SMOOTH := 30  # 0.5 s.

var galaxy: Galaxy
var system: System
var point: SpaceObject
var hazard: VortexHazard
var timeline: VortexTimeline
var open_at: int


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	point = Content.instantiate(&"b5:jump_point")
	system.add_object(point)
	point.place(Transform3D(Basis(Vector3.UP, 0.4), Vector3(100, 20, -50)))
	hazard = point.get_component(VortexHazard)
	timeline = point.get_component(VortexTimeline)
	timeline.open(0)
	open_at = timeline.ticks_for(&"open")


## The frame's local point [param local] in the world.
func _world(local: Vector3) -> Vector3:
	return point.global_transform * local


func _local(world: Vector3) -> Vector3:
	return point.global_transform.affine_inverse() * world


## A ride from local [param at] (just inside the mouth) with local velocity
## [param velocity], facing [param facing] (local).
func _ride(at: Vector3, velocity: Vector3, radius := 10.0, facing := Basis()) -> EntryRide:
	var frame := point.global_transform
	var start := Transform3D(frame.basis * facing, frame * at)
	return EntryRide.into(hazard, start, frame.basis * velocity, radius, 1000, TICKS, SMOOTH)


## Where a local point is in the tunnel: its offset from the axis over the
## cone's size at its depth (the mouth's offset it is in line with).
func _lane(local: Vector3) -> Vector2:
	return Vector2(local.x, local.y) / (1.0 - (-local.z) / hazard.length)


func test_it_starts_where_the_ship_crossed_and_ends_past_the_transition() -> void:
	var ride := _ride(Vector3(300, -200, -5), Vector3(0, 0, -400))
	assert_almost_eq(ride.transform_at(1000).origin, _world(Vector3(300, -200, -5)), Vector3.ONE * 1e-6)
	assert_eq(ride.end_tick, 1000 + TICKS)
	var depth := -_local(ride.transform_at(ride.end_tick).origin).z
	assert_gt(depth, hazard.transition_depth, "VortexHazard sends it to hyperspace there")
	assert_almost_eq(depth, hazard.transition_depth, 2.0)


func test_it_only_goes_deeper() -> void:
	var ride := _ride(Vector3(300, -200, -5), Vector3(0, 0, -400))
	var last := -INF
	for tick in range(1000, 1000 + TICKS + 1):
		var depth := -_local(ride.transform_at(tick).origin).z
		assert_gt(depth, last, "tick %d" % tick)
		last = depth


func test_it_keeps_its_place_in_the_cone() -> void:
	# Straight in: about the same lane all the way, so ships entering together
	# never meet; to an observer they converge with the cone. (Flying parallel
	# to the axis is a slight outward drift against the narrowing cone, eased
	# out like any other over the smoothing: under 1% here.)
	var ride := _ride(Vector3(300, -200, -5), Vector3(0, 0, -400))
	var start_lane := _lane(_local(ride.transform_at(1000).origin))
	var lane := _lane(_local(ride.transform_at(1000 + SMOOTH).origin))
	assert_almost_eq(lane, start_lane, start_lane.abs() * 0.01, "close to where it came in")
	for tick in range(1000 + SMOOTH, 1000 + TICKS + 1, 7):
		assert_almost_eq(_lane(_local(ride.transform_at(tick).origin)), lane, Vector2.ONE * 0.01, "tick %d" % tick)


func test_two_ships_entering_together_stay_apart() -> void:
	var a := _ride(Vector3(30, 0, -5), Vector3(0, 0, -400))
	var b := _ride(Vector3(-30, 0, -5), Vector3(0, 0, -400))
	for tick in range(1000, 1000 + TICKS + 1):
		assert_gt(a.transform_at(tick).origin.distance_to(b.transform_at(tick).origin), 10.0, "tick %d" % tick)


func test_an_angled_entry_eases_onto_its_lane() -> void:
	# Sideways at the mouth: the drift eases out over 0.5 s, no snap.
	var ride := _ride(Vector3(0, 0, -5), Vector3(200, 0, -400))
	var start_velocity := (ride.transform_at(1001).origin - ride.transform_at(1000).origin) / DT
	assert_almost_eq(_local(point.global_position + start_velocity).x, 200.0, 10.0,
			"keeps its sideways speed at first")
	var lane := _lane(_local(ride.transform_at(1000 + SMOOTH).origin))
	assert_gt(lane.x, 0.0, "drifted the way it was going")
	for tick in range(1000 + SMOOTH, 1000 + TICKS + 1, 9):
		assert_almost_eq(_lane(_local(ride.transform_at(tick).origin)), lane, Vector2.ONE * 0.01,
				"then in its lane (tick %d)" % tick)


func test_its_nose_turns_down_the_tunnel() -> void:
	var turned := Basis(Vector3.UP, 0.5) * Basis(Vector3.FORWARD, 0.3)  # Yawed, rolled.
	var ride := _ride(Vector3(0, 0, -5), Vector3(0, 0, -400), 10.0, turned)
	var frame := point.global_transform.basis
	var at_start := ride.transform_at(1000).basis
	for axis in 3:
		assert_almost_eq(at_start[axis], (frame * turned)[axis], Vector3.ONE * 1e-6, "as it came in")
	var nose := -ride.transform_at(1000 + SMOOTH).basis.z
	assert_almost_eq(nose, -frame.z.normalized(), Vector3.ONE * 1e-4, "parallel to the axis, inward")
	assert_almost_eq(-ride.transform_at(1000 + TICKS).basis.z, -frame.z.normalized(), Vector3.ONE * 1e-4)


func test_a_ship_entering_near_the_rim_clears_the_wall() -> void:
	# A strictly kept lane near the rim would graze the narrow end: it is
	# nudged in, enough to keep its radius off the wall at the transition.
	var radius := 40.0
	var ride := _ride(Vector3(hazard.mouth_width - radius - 5.0, 0, -5), Vector3(0, 0, -400), radius)
	for tick in range(1000, 1000 + TICKS + 1, 5):
		var local := _local(ride.transform_at(tick).origin)
		assert_gt(hazard.wall_distance(local), radius, "tick %d" % tick)


func test_it_speeds_up_into_the_vortex() -> void:
	var ride := _ride(Vector3(0, 0, -5), Vector3(0, 0, -400))
	var first := ride.transform_at(1001).origin.distance_to(ride.transform_at(1000).origin) / DT
	var last := ride.transform_at(1000 + TICKS).origin.distance_to(ride.transform_at(999 + TICKS).origin) / DT
	assert_almost_eq(ride.velocity_at(1000).length(), 400.0, 0.01, "from the speed it came in at")
	assert_almost_eq(first, 400.0, 50.0, "(the first tick already a little faster)")
	assert_gt(last, 5000.0, "sucked in")


func test_its_entry_speed_is_its_speed_at_the_mouth() -> void:
	var ride := _ride(Vector3(0, 0, -5), Vector3(100, 0, -400))
	assert_almost_eq(ride.entry_speed(), Vector2(100, 400).length(), 1e-6)


func test_it_drives_from_its_start_and_holds_at_its_end() -> void:
	var ride := _ride(Vector3(0, 0, -5), Vector3(0, 0, -400))
	assert_false(ride.drives(999))
	assert_true(ride.drives(1000))
	assert_true(ride.drives(1000 + TICKS + 30), "it never gives the ship back: hyperspace takes it")
	assert_eq(ride.transform_at(1000 + TICKS + 30), ride.transform_at(1000 + TICKS))


func test_its_velocity_matches_its_path() -> void:
	var ride := _ride(Vector3(0, 0, -5), Vector3(50, 0, -400))
	var mid := (ride.transform_at(1041).origin - ride.transform_at(1039).origin) / (2.0 * DT)
	assert_almost_eq(ride.velocity_at(1040), mid, Vector3.ONE * 0.5)
	mid = (ride.transform_at(1016).origin - ride.transform_at(1014).origin) / (2.0 * DT)
	assert_almost_eq(ride.velocity_at(1015), mid, Vector3.ONE * 0.5, "while easing onto its lane")
	assert_eq(ride.velocity_at(1000 + TICKS + 1), Vector3.ZERO, "held at the end")


func test_it_survives_the_trip_to_clients() -> void:
	var ride := _ride(Vector3(300, -200, -5), Vector3(80, 0, -400))
	var copy := EntryRide.from_data(ride.to_data())
	for tick in [1000, 1013, 1031, 1100, 1120]:
		assert_eq(copy.transform_at(tick), ride.transform_at(tick))
	assert_eq(copy.start_tick, ride.start_tick)
	assert_eq(copy.entry_speed(), ride.entry_speed())
	assert_null(EntryRide.from_data({}))


# --- On a ship ----------------------------------------------------------------

const Ticks := preload("res://tests/unit/ticks.gd")


func _starfury(local: Vector3, velocity: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.place(Transform3D(point.global_basis, _world(local)))
	ship.linear_velocity = point.global_basis * velocity
	return ship


func test_crossing_the_mouth_takes_its_control() -> void:
	var ship := _starfury(Vector3(100, 0, 3), Vector3(0, 0, -400))  # 3 m out, 6.7 m a tick in.
	await Ticks.run(2, open_at + 1)
	assert_not_null(ship.rides.entry, "riding in")
	if ship.rides.entry == null:
		return
	assert_true(ship.freeze, "held on its path: thrust doesn't move it")
	assert_eq(ship.linear_velocity, Vector3.ZERO, "none on the held body (a conveyor belt in Jolt)")
	var ride := ship.rides.entry
	assert_almost_eq(ship.global_position, ride.transform_at(open_at + 3).origin, Vector3.ONE * 0.01, "on the path")
	assert_almost_eq(ship.motion_velocity(), ride.velocity_at(open_at + 3), Vector3.ONE * 1e-3, "for snapshots")
	assert_almost_eq(ride.entry_speed(), 400.0, 15.0, "(plus the pull's first tick)")


func test_no_ride_before_it_is_fully_open() -> void:
	var ship := _starfury(Vector3(100, 0, 3), Vector3(0, 0, -400))
	await Ticks.run(2, 1)
	assert_null(ship.rides.entry)


func test_a_blue_exit_takes_no_one_in() -> void:
	(point.get_component(JumpVortex) as JumpVortex).direction = JumpVortex.Direction.EXIT
	var ship := _starfury(Vector3(100, 0, 3), Vector3(0, 0, -400))
	await Ticks.run(2, open_at + 1)
	assert_null(ship.rides.entry)


func test_a_ship_outside_the_mouth_is_not_taken() -> void:
	var ship := _starfury(Vector3(3000, 0, 3), Vector3(0, 0, -400))
	await Ticks.run(2, open_at + 1)
	assert_null(ship.rides.entry)


# --- The pilot's client -------------------------------------------------------

## The pilot's client: our own ship, riding in from tick 1000 by our prediction.
func _riding() -> Ship:
	var ship := _starfury(Vector3(0, 0, -5), Vector3(0, 0, -400))
	ship.prediction_forced = true
	ship.rides.start_entry(_ride(Vector3(0, 0, -5), Vector3(0, 0, -400)).to_data())
	return ship


func test_server_states_dont_move_a_ship_riding_in() -> void:
	# The ride is a function of the tick: the server's states, older and frozen,
	# change nothing; nor do states from before the crossing.
	var ship := _riding()
	var server := FlightIntegrator.FlightState.new()
	server.transform = Transform3D(Basis(), Vector3(1e6, 0, 0))  # Wherever: it must not be used.
	assert_eq(ship.reconciler.ride_overrides(server, 995, 1010, false).size(), 1, "from before it crossed")
	assert_eq(ship.reconciler.ride_overrides(server, 1004, 1010, true).size(), 1, "riding on the server too")
	assert_eq(ship.reconciler.ride_overrides(server, 1200, 1210, true).size(), 1,
			"past its end, waiting for hyperspace: still ours")


func test_a_ride_the_server_never_started_is_dropped() -> void:
	# Our prediction crossed the mouth, the server's ship didn't (a collision,
	# say): once the server's states show it still flying, we fly it again.
	var ship := _riding()
	var server := FlightIntegrator.FlightState.new()
	server.transform = ship.global_transform
	assert_eq(ship.reconciler.ride_overrides(server, 1002, 1010, false).size(), 1,
			"a tick or two late is normal: the server may cross a tick after us")
	assert_true(ship.reconciler.ride_overrides(server, 1000 + ShipReconciler.ENTRY_SLACK_TICKS, 1020,
			false).is_empty(), "replayed as usual")
	assert_null(ship.rides.entry, "dropped")
	assert_false(ship.freeze)


func test_the_servers_ride_replaces_ours() -> void:
	var ship := _riding()
	var server_ride := _ride(Vector3(0.5, 0, -5), Vector3(0, 0, -401))
	ship._receive_entry_ride(server_ride.to_data())
	assert_eq(ship.rides.entry.transform_at(1050), server_ride.transform_at(1050))
	var server := FlightIntegrator.FlightState.new()
	assert_eq(ship.reconciler.ride_overrides(server, 1000 + ShipReconciler.ENTRY_SLACK_TICKS + 5, 1020,
			false).size(), 1, "the server said so: never dropped")


# --- Into hyperspace ----------------------------------------------------------

func test_its_speed_at_the_mouth_is_its_speed_out_of_the_blue_exit() -> void:
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	var exit: SpaceObject = Content.instantiate(&"b5:jump_point")
	hyperspace.add_object(exit)
	exit.place(point.global_transform)
	(exit.get_component(JumpVortex) as JumpVortex).direction = JumpVortex.Direction.EXIT
	(exit.get_component(VortexTimeline) as VortexTimeline).open(0)
	var entrance: JumpEntrance = point.get_component(JumpEntrance)
	entrance.pair_with(exit)
	var ship := _starfury(Vector3(100, 0, -5), Vector3(0, 0, -400))
	ship.rides.start_entry(_ride(Vector3(100, 0, -5), Vector3(0, 0, -400)).to_data())
	ship.place(ship.rides.entry.transform_at(ship.rides.entry.end_tick))
	entrance.enter(ship, 1000 + TICKS)
	var arrived := hyperspace.get_ships()
	assert_eq(arrived.size(), 1)
	if arrived.size() == 1:
		var out := VortexRide.from_data((arrived[0] as Ship).ride_data)
		assert_almost_eq(out.exit_speed, 400.0, 1.0, "not the held body's zero")


func test_with_no_blue_pair_it_arrives_at_its_mouth_speed() -> void:
	# A jump point made on its own: it arrives where it was, at the speed it
	# crossed the mouth at (not its speed on the ride, held at the end).
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	var ship := _starfury(Vector3(100, 0, -5), Vector3(0, 0, -400))
	ship.rides.start_entry(_ride(Vector3(100, 0, -5), Vector3(0, 0, -400)).to_data())
	ship.place(ship.rides.entry.transform_at(ship.rides.entry.end_tick))
	(point.get_component(JumpEntrance) as JumpEntrance).enter(ship, 1000 + TICKS)
	var arrived := hyperspace.get_ships()
	assert_eq(arrived.size(), 1)
	if arrived.size() == 1:
		assert_almost_eq((arrived[0] as Ship).linear_velocity.length(), 400.0, 1.0)


func test_a_ride_hyperspace_never_takes_ends_its_ship() -> void:
	# Held at its end with no control: if nothing takes it (no entrance, say),
	# the server doesn't leave it there for good.
	var ship := _starfury(Vector3(100, 0, -5), Vector3(0, 0, -400))
	ship.rides.start_entry(_ride(Vector3(100, 0, -5), Vector3(0, 0, -400)).to_data())
	hazard.transition_depth = 12000.0  # Its end no longer reaches the transition.
	await Ticks.run(3, 1000 + TICKS + EntryRide.LOST_TICKS)
	assert_true(not is_instance_valid(ship) or ship.is_queued_for_deletion(), "lost in the vortex")


# --- Leftovers (owner, 2026-12-05) --------------------------------------------

## A server state for our ship: at local [param local] moving at local
## [param velocity], after input [param ack].
func _server_state(local: Vector3, velocity: Vector3) -> FlightIntegrator.FlightState:
	var s := FlightIntegrator.FlightState.new()
	s.transform = Transform3D(point.global_basis, _world(local))
	s.linear_velocity = point.global_basis * velocity
	return s


func test_a_replay_that_crosses_the_mouth_starts_the_ride_there() -> void:
	# Our live prediction didn't cross (or dropped its ride), but replaying
	# from the server's state does: that is what the server will do, so the
	# ride starts at the tick the replay crossed, from the replayed state.
	var ship := _starfury(Vector3(100, 0, 50), Vector3(0, 0, -400))
	ship.prediction_forced = true
	var ack := open_at + 10
	ship.reconciler.reconcile(_server_state(Vector3(100, 0, 3), Vector3(0, 0, -400)), ack, ack + 5)
	assert_not_null(ship.rides.entry, "riding in")
	if ship.rides.entry == null:
		return
	assert_eq(ship.rides.entry.start_tick, ack + 2, "crossed while stepping tick ack + 1, found at the next")
	assert_lt(-_local(ship.rides.entry.start.origin).z, 10.0, "just in")
	assert_gt(-_local(ship.rides.entry.start.origin).z, 0.0)
	assert_true(ship.freeze, "held on it")
	assert_false(ship.rides.entry_confirmed, "ours until the server's comes")


func test_a_late_server_crossing_keeps_the_pilot_riding() -> void:
	# Our prediction crossed at 1000; the server's ship, a little behind ours,
	# crosses later. When its states show it still flying, we drop our ride and
	# replay: the replay crosses again, so we ride on with no snap back.
	var ship := _riding()
	var start := ship.rides.entry.start_tick
	var ack := start + ShipReconciler.ENTRY_SLACK_TICKS
	ship.reconciler.reconcile(_server_state(Vector3(0, 0, 12), Vector3(0, 0, -400)), ack, ack + 4)
	assert_not_null(ship.rides.entry, "riding again")
	if ship.rides.entry:
		assert_eq(ship.rides.entry.start_tick, ack + 3, "where the server's ship crosses (12 m at 6.7 m a tick, plus the pull)")


func test_the_servers_ride_eases_in() -> void:
	# The server's ride differs a little from ours (its state at the mouth):
	# no jump, it eases over to it within about 100 ms.
	var ship := _riding()
	var tick := 1010
	ship.place(ship.rides.entry.transform_at(tick))
	var shown := ship.global_position
	var server_ride := _ride(Vector3(0.5, 0, -5), Vector3(0, 0, -401))
	var was: int = NetworkTime._tick
	NetworkTime._tick = tick  # The client's own tick (netfox doesn't run in tests).
	ship._receive_entry_ride(server_ride.to_data())
	NetworkTime._tick = was
	assert_almost_eq(ship.global_position, shown, Vector3.ONE * 1e-6, "no jump when it arrives")
	ship.rides.follow(tick)
	var gap := ship.global_position.distance_to(server_ride.transform_at(tick + 1).origin)
	assert_gt(gap, 0.05, "still easing")
	for t in range(tick + 1, tick + 20):
		ship.rides.follow(t)
	assert_almost_eq(ship.global_position, server_ride.transform_at(tick + 20).origin, Vector3.ONE * 1e-3, "on it")


func test_players_aboard_get_the_ride_too() -> void:
	# A passenger's client, not predicting the ship, keeps its ride: their
	# flash, and their helm if they take it partway (then prediction follows it).
	var ship := _starfury(Vector3(0, 0, -5), Vector3(0, 0, -400))
	var ride := _ride(Vector3(0, 0, -5), Vector3(0, 0, -400))
	ship._receive_entry_ride(ride.to_data())
	assert_not_null(ship.rides.entry)
	assert_true(ship.rides.is_on(), "no one aboard fires")
	ship.prediction_forced = true  # They took the helm.
	for t in range(1040, 1080):
		ship.rides.follow(t)
	assert_almost_eq(ship.global_position, ride.transform_at(1080).origin, Vector3.ONE * 1e-2,
			"on the ride (eased over from where it was drawn)")
	var server := FlightIntegrator.FlightState.new()
	assert_eq(ship.reconciler.ride_overrides(server, 1040, 1045, false).size(), 1, "the server's own: kept")


func test_taking_the_helm_partway_eases_onto_the_ride() -> void:
	# A passenger's client drew the ship from snapshots, a little behind; once
	# they predict it, it eases onto the ride instead of jumping.
	var ship := _starfury(Vector3(0, 0, -5), Vector3(0, 0, -400))
	var ride := _ride(Vector3(0, 0, -5), Vector3(0, 0, -400))
	ship._receive_entry_ride(ride.to_data())
	ship.place(ride.transform_at(1037))  # Drawn 3 ticks behind.
	var shown := ship.global_position
	ship.prediction_forced = true
	ship.rides.follow(1040)
	assert_lt(ship.global_position.distance_to(shown), ship.global_position.distance_to(
			ride.transform_at(1041).origin), "nearer where it was drawn than the ride, at first")
	for t in range(1041, 1070):
		ship.rides.follow(t)
	assert_almost_eq(ship.global_position, ride.transform_at(1070).origin, Vector3.ONE * 1e-2,
			"on it within half a second")


func test_a_ship_crossing_by_itself_is_on_its_ride_at_once() -> void:
	# The pilot's own crossing (check_entry) starts the ride where the ship is:
	# nothing to ease.
	var ship := _starfury(Vector3(100, 0, 3), Vector3(0, 0, -400))
	await Ticks.run(2, open_at + 1)
	var ride := ship.rides.entry
	assert_not_null(ride)
	if ride:
		assert_almost_eq(ship.global_position, ride.transform_at(open_at + 3).origin, Vector3.ONE * 1e-6)

## A vortex on rails moves (a gate's beside Babylon 5, owner 2026-12-07): the
## ride in is the same path in its moving frame, from the ship's speed
## relative to it, and that relative speed is its entry speed.
func test_a_ride_into_a_moving_vortex_moves_with_it() -> void:
	var drift := Vector3(0, 0, -2257.0)
	var frame := point.global_transform
	var at := Vector3(20, -10, -1)
	var velocity := Vector3(5, 0, -200)
	var start := Transform3D(frame.basis, frame * at)
	var still := EntryRide.into(hazard, start, frame.basis * velocity, 10.0, 1000, TICKS, SMOOTH)
	var moving := EntryRide.into(hazard, start, frame.basis * velocity + drift, 10.0, 1000, TICKS, SMOOTH,
			drift)
	for tick in [1000, 1015, 1060, 1120, 1130]:
		var carried: Vector3 = drift * (tick - 1000) * DT
		assert_almost_eq(moving.transform_at(tick).origin, still.transform_at(tick).origin + carried,
				Vector3.ONE * 1e-6, "tick %d" % tick)
		if tick <= 1120:
			assert_almost_eq(moving.velocity_at(tick), still.velocity_at(tick) + drift, Vector3.ONE * 1e-6)
	assert_almost_eq(moving.velocity_at(1130), drift, Vector3.ONE * 1e-6, "held at its end, moving with it")
	assert_almost_eq(moving.entry_speed(), still.entry_speed(), 1e-6, "its speed relative to the vortex")
	var copy := EntryRide.from_data(moving.to_data())
	assert_almost_eq(copy.transform_at(1060).origin, moving.transform_at(1060).origin, Vector3.ONE * 1e-6)


## Rails curve: the ride keeps its place in a vortex that is speeding up, held
## at its end too (Proxima's gate, bug 2026-12-25).
func test_a_ride_follows_a_vortex_that_accelerates() -> void:
	var drift := Vector3(0, 0, -2257.0)
	var pull := Vector3(0.9, 0, 0.3)
	var start := Transform3D(point.global_basis, _world(Vector3(20, -10, -1)))
	var velocity := point.global_basis * Vector3(5, 0, -200)
	var still := EntryRide.into(hazard, start, velocity, 10.0, 1000, TICKS, SMOOTH)
	var ride := EntryRide.from_data(EntryRide.into(hazard, start, velocity + drift, 10.0, 1000, TICKS, SMOOTH,
			drift, pull).to_data())  # As the pilot's client gets it.
	for tick in [1000, 1015, 1060, 1120, 1180]:
		var t: float = (tick - 1000) * DT
		assert_almost_eq(ride.transform_at(tick).origin, still.transform_at(tick).origin + drift * t
				+ pull * 0.5 * t * t, Vector3.ONE * 1e-6, "tick %d" % tick)
		assert_almost_eq(ride.velocity_at(tick), still.velocity_at(tick) + drift + pull * t,
				Vector3.ONE * 1e-6, "velocity at tick %d" % tick)
