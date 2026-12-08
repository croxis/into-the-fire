extends GutTest
## Coming out of a blue exit vortex (hyperspace slice 1b, owner 2026-12-05): a
## ship arriving through a jump point rides out of the paired exit on a fixed
## path from the transition depth to the mouth, with no control: keeping its
## place in the widening cone (slice 1c, owner: a straight line from the cone's
## point, so ships riding out together never meet; parallel in the tunnel), and is given back to its pilot at a known tick, already flying out.
## The path is a function of the tick alone, so the pilot's client places its
## own ship exactly as the server does: no prediction, no correction.

const DT := 1.0 / 60.0

## A blue exit at the origin facing +Z out of its mouth (ships came in along -Z).
var frame := Transform3D(Basis(Vector3.UP, 0.4), Vector3(100, 20, -50))
const LENGTH := 13330.0  # The cone's length, mouth to point.
## Its lane at the mouth: (150, -80) at the transition, in line with the point.
var lane := Vector2(150, -80) / (1.0 - 9500.0 / LENGTH)


func _ride(exit_speed := 300.0) -> VortexRide:
	return VortexRide.out_of(frame, Vector2(150, -80), 9500.0, exit_speed, 1000, 90, LENGTH)


func test_it_starts_at_the_transition_depth_and_ends_at_the_mouth() -> void:
	var ride := _ride()
	var local_start := frame.affine_inverse() * ride.transform_at(1000).origin
	var local_end := frame.affine_inverse() * ride.transform_at(1090).origin
	assert_almost_eq(local_start, Vector3(150, -80, -9500), Vector3.ONE * 1e-6, "deep in, off the axis as it came in")
	assert_almost_eq(local_end, Vector3(lane.x, lane.y, 0), Vector3.ONE * 1e-6, "at the mouth, in its lane")


func test_it_keeps_its_place_in_the_cone_and_only_goes_outward() -> void:
	# Ships arriving together must not cross paths (owner, 2026-12-05): each
	# keeps its offset over the cone's size at its depth.
	var ride := _ride()
	var last := -INF
	for tick in range(1000, 1091):
		var local := frame.affine_inverse() * ride.transform_at(tick).origin
		assert_almost_eq(Vector2(local.x, local.y) / (1.0 + local.z / LENGTH), lane, Vector2.ONE * 1e-3)
		assert_gt(local.z, last, "always outward (tick %d)" % tick)
		last = local.z


func test_it_faces_out_of_the_mouth() -> void:
	var ride := _ride()
	var forward := -ride.transform_at(1050).basis.z  # A ship's nose is its -Z.
	assert_almost_eq(forward, frame.basis.z.normalized(), Vector3.ONE * 1e-6)


func test_its_velocity_matches_its_path() -> void:
	var ride := _ride()
	var mid := (ride.transform_at(1051).origin - ride.transform_at(1049).origin) / (2.0 * DT)
	assert_almost_eq(ride.velocity_at(1050), mid, Vector3.ONE * 1e-3)
	assert_almost_eq(ride.velocity_at(1090), ride.exit_velocity(), Vector3.ONE * 1e-6)


func test_it_leaves_at_its_exit_speed() -> void:
	var ride := _ride(300.0)
	var last_step := ride.transform_at(1090).origin - ride.transform_at(1089).origin
	# The last tick's average speed: the speed falls evenly (from about 12 km/s
	# here) to the exit speed at the mouth, so a little over it.
	assert_almost_eq(last_step.length() / DT, 300.0, 100.0, "about the exit speed at the end")
	var line := (ride.transform_at(1090).origin - ride.transform_at(1000).origin).normalized()
	assert_almost_eq(ride.exit_velocity(), line * 300.0, Vector3.ONE * 1e-6, "along its lane")


func test_a_fast_ship_still_never_goes_backward() -> void:
	# Faster than the path allows (it would have to overshoot the mouth and come
	# back): the exit speed is capped.
	var ride := _ride(50000.0)
	var last := -INF
	for tick in range(1000, 1091):
		var z := (frame.affine_inverse() * ride.transform_at(tick).origin).z
		assert_gt(z, last)
		last = z


func test_it_drives_only_until_its_end() -> void:
	var ride := _ride()
	assert_true(ride.drives(1000))
	assert_true(ride.drives(1089))
	assert_false(ride.drives(1090), "the pilot has it from the end tick")


func test_it_survives_the_trip_to_clients() -> void:
	# Spawn data: the pilot's client gets it with the ship.
	var ride := _ride()
	var copy := VortexRide.from_data(ride.to_data())
	for tick in [1000, 1033, 1090]:
		assert_almost_eq(copy.transform_at(tick).origin, ride.transform_at(tick).origin, Vector3.ONE * 1e-6)
	assert_eq(copy.end_tick, ride.end_tick)
	assert_eq(copy.exit_velocity(), ride.exit_velocity())


# --- On a ship ----------------------------------------------------------------

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System


func _starfury() -> Ship:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	return ship


func test_a_riding_ship_follows_the_path_then_flies_on() -> void:
	var ship := _starfury()
	var ride := VortexRide.out_of(frame, Vector2(150, -80), 9500.0, 300.0, 1, 30, LENGTH)
	ship.ride_data = ride.to_data()
	await Ticks.run(15, 1)
	assert_almost_eq(ship.global_position, ride.transform_at(16).origin, Vector3.ONE * 0.01, "on the path")
	assert_true(ship.freeze, "held on it: thrust doesn't move it")
	assert_eq(ship.linear_velocity, Vector3.ZERO,
			"none on the held body: Jolt would take it as a conveyor-belt surface for what touches it")
	assert_almost_eq(ship.motion_velocity(), ride.velocity_at(16), Vector3.ONE * 1e-3,
			"its speed on the path, for snapshots")
	await Ticks.run(20, 16)
	assert_false(ship.freeze, "given back to its pilot")
	assert_true(ship.ride_data.is_empty(), "the ride is over")
	var local := frame.affine_inverse() * ship.global_position
	assert_gt(local.z, 0.0, "out of the mouth")
	assert_almost_eq(ship.linear_velocity, ride.exit_velocity(), Vector3.ONE * 1.0, "flying out")


func test_the_pilots_client_keeps_its_ride_against_older_server_states() -> void:
	# While its own ride drives the ship, a server state (frozen, behind) changes
	# nothing; one from before the release is replaced by the ride's end.
	var ship := _starfury()
	var ride := VortexRide.out_of(frame, Vector2(0, 0), 9500.0, 300.0, 100, 30, LENGTH)
	ship.ride_data = ride.to_data()
	var server := FlightIntegrator.FlightState.new()
	server.transform = Transform3D(Basis(), Vector3(1e6, 0, 0))  # Wherever: it must not be used.
	assert_eq(ship.reconciler.ride_overrides(server, 110, 120).size(), 1,
			"still riding here: the ride drives, nothing is replayed")
	assert_true(ship.reconciler.ride_overrides(server, 135, 140).is_empty(),
			"a state from after the release: as usual")
	var last := ship.reconciler.ride_overrides(server, 129, 140)
	assert_eq(last.size(), 2, "the state after the last riding tick still says frozen: the ride's end instead")
	var replaced := ship.reconciler.ride_overrides(server, 110, 140)
	assert_eq(replaced.size(), 2, "released since: start from the ride's end")
	if replaced.size() == 2:
		var start: FlightIntegrator.FlightState = replaced[0]
		assert_almost_eq(start.transform.origin, ride.transform_at(130).origin, Vector3.ONE * 1e-6)
		assert_eq(start.linear_velocity, ride.exit_velocity())
		assert_eq(replaced[1], 129, "as if the server had acked the last riding tick")

## A vortex on rails (a gate's beside Babylon 5, owner 2026-12-07) moves at its
## body's speed: a ride out of it is the same path carried along with it.
func test_a_ride_out_of_a_moving_vortex_moves_with_it() -> void:
	var drift := Vector3(0, 0, -2257.0)
	var still := _ride()
	var moving := VortexRide.out_of(frame, Vector2(150, -80), 9500.0, 300.0, 1000, 90, LENGTH, drift)
	for tick in [1000, 1045, 1090]:
		var carried: Vector3 = drift * (tick - 1000) * DT
		assert_almost_eq(moving.transform_at(tick).origin, still.transform_at(tick).origin + carried,
				Vector3.ONE * 1e-6, "tick %d" % tick)
		assert_almost_eq(moving.velocity_at(tick), still.velocity_at(tick) + drift, Vector3.ONE * 1e-6)
	assert_almost_eq(moving.exit_velocity(), still.exit_velocity() + drift, Vector3.ONE * 1e-6,
			"it leaves at its exit speed relative to the vortex")
	var copy := VortexRide.from_data(moving.to_data())
	assert_almost_eq(copy.transform_at(1045).origin, moving.transform_at(1045).origin, Vector3.ONE * 1e-6,
			"the drift reaches clients")
