extends GutTest
## Rides into and out of a vortex (EntryRide, VortexRide) count the server's
## ticks. The pilot's client runs its own ship k ticks ahead of them (the server
## applies its input for tick T at its tick T + k, PredictionClock), so there a
## ride is at T + k (Ship.rides.tick_here), as rails are. Read at T, the pilot's
## ride was k ticks behind the server's: a lag run (2026-12-07, k = 6) slid the
## ship 149 m onto the server's entry ride through Ran's moving gate, and
## corrected it 24-29 m as the ride out of hyperspace's blue exit ended.

const K := 6
const LENGTH := 13330.0

var galaxy: Galaxy
var system: System
var frame := Transform3D(Basis(Vector3.UP, 0.4), Vector3(100, 20, -50))


func _pilots_ship() -> Ship:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.prediction_forced = true
	var clock := PredictionClock.new()
	clock._offset = K  # Settled: the server applies our input K ticks after its number.
	clock.target = K
	ship.reconciler.prediction_clock_override = clock
	return ship


func test_the_pilots_client_reads_rides_k_ticks_on() -> void:
	var ship := _pilots_ship()
	assert_eq(ship.rides.tick_here(100), 100 + K)


func test_off_the_pilots_client_rides_are_read_at_the_tick() -> void:
	var ship := _pilots_ship()
	ship.prediction_forced = false
	assert_eq(ship.rides.tick_here(100), 100)


func test_the_pilot_rides_out_where_the_server_has_the_ship() -> void:
	var ship := _pilots_ship()
	var ride := VortexRide.out_of(frame, Vector2(150, -80), 9500.0, 300.0, 1000, 90, LENGTH)
	ship.ride_data = ride.to_data()
	ship.rides.follow(1020 - K)  # Our tick 1014 is the server's 1020: placed for its 1021.
	assert_almost_eq(ship.global_position, ride.transform_at(1021).origin, Vector3.ONE * 1e-6)


func test_the_pilots_ride_out_ends_k_ticks_early_by_our_count() -> void:
	var ship := _pilots_ship()
	var ride := VortexRide.out_of(frame, Vector2(0, 0), 9500.0, 300.0, 100, 30, LENGTH)
	ship.ride_data = ride.to_data()
	var server := FlightIntegrator.FlightState.new()
	server.transform = Transform3D(Basis(), Vector3(1e6, 0, 0))  # Wherever: it must not be used.
	# The server's ride ends at its tick 130: our 124. Having run our 123, the
	# next tick is the release.
	assert_eq(ship.reconciler.ride_overrides(server, 110 - K, 122).size(), 1, "still riding after our 122")
	var replaced := ship.reconciler.ride_overrides(server, 110 - K, 123)
	assert_eq(replaced.size(), 2, "released at our 124: start from the ride's end")
	if replaced.size() == 2:
		assert_almost_eq((replaced[0] as FlightIntegrator.FlightState).transform.origin,
				ride.transform_at(130).origin, Vector3.ONE * 1e-6)
		assert_eq(replaced[1], 130 - K - 1, "as if the server had acked our tick before its end")
	assert_true(ship.reconciler.ride_overrides(server, 130 - K, 140).is_empty(),
			"a state from after the server's release (its tick 130 + 1): as usual")


func test_a_ride_the_pilot_starts_is_numbered_by_the_servers_ticks() -> void:
	var ship := _pilots_ship()
	var point := Content.instantiate(&"b5:jump_point") as SpaceObject
	system.add_object(point)
	var hazard: VortexHazard = point.get_component(VortexHazard)
	var at := Transform3D(Basis(), Vector3(0, 0, -50))
	var data := ship.rides.begin_entry(hazard, at, Vector3(0, 0, -300), 500)
	assert_eq(data.start_tick, 500 + K, "our tick 500 is the server's 506")
	ship.rides.follow(500)
	assert_almost_eq(ship.global_position, ship.rides.entry.transform_at(500 + K + 1).origin, Vector3.ONE * 1e-6,
			"and it rides on from there")


func test_a_frozen_state_from_the_last_riding_tick_never_puts_us_back_on_the_ride() -> void:
	# Our clock says K, but this state's input waited one tick less on the
	# server: its tick 129, the last riding one, still frozen (lag run
	# 2026-12-08: taken as after the ride, it froze us back at the mouth, 41 m).
	var ship := _pilots_ship()
	var ride := VortexRide.out_of(frame, Vector2(0, 0), 9500.0, 300.0, 100, 30, LENGTH)
	ship.ride_data = ride.to_data()
	var server := FlightIntegrator.FlightState.new()
	server.transform = ride.transform_at(129)
	var ack := 130 - K  # Our clock: the server's 130, after the ride.
	var out := ship.reconciler.ride_overrides(server, ack, 130 - K + 5, true, 129)
	assert_eq(out.size(), 2, "we've run past the ride's end: start from it, not from the frozen state")
	assert_true(ship.reconciler.ride_overrides(server, ack, 130 - K + 5, false, 130).is_empty(),
			"a state from the server's own end tick on: as usual")


func test_a_later_freeze_after_the_ride_is_the_servers() -> void:
	# Held again long after riding out (a launch arm, docking): the server's
	# frozen state stands, not the old ride's end (review 2026-12-08).
	var ship := _pilots_ship()
	var ride := VortexRide.out_of(frame, Vector2(0, 0), 9500.0, 300.0, 100, 30, LENGTH)
	ship.ride_data = ride.to_data()
	var server := FlightIntegrator.FlightState.new()
	assert_true(ship.reconciler.ride_overrides(server, 300 - K, 310, true, 300).is_empty())
