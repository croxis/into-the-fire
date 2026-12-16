extends GutTest
## JumpRunPilot (--jump): the test player's own way into a gate's vortex.

var mouth := Transform3D(Basis(Vector3.UP, 0.7), Vector3(1.0e11, 2000.0, -5000.0))


func test_in_front_and_on_the_axis_it_goes_in() -> void:
	var at := mouth * Vector3(50.0, -40.0, 3000.0)
	var want := JumpRunPilot.wanted_velocity(at, mouth)
	assert_almost_eq(want, -mouth.basis.z * JumpRunPilot.ENTRY_SPEED, Vector3.ONE * 1e-3)


func test_close_to_the_mouth_on_the_axis_it_keeps_going_in() -> void:
	var want := JumpRunPilot.wanted_velocity(mouth * Vector3(-180.0, 190.0, 400.0), mouth)
	assert_almost_eq(want, -mouth.basis.z * JumpRunPilot.ENTRY_SPEED, Vector3.ONE * 1e-3)


func test_far_out_on_the_axis_it_goes_to_one_side_first() -> void:
	# Where it launches from Babylon 5 in Ran: B5 is on the axis between it and the mouth.
	var want := mouth.basis.inverse() * JumpRunPilot.wanted_velocity(mouth * Vector3(-260.0, 70.0, 32800.0), mouth)
	assert_lt(want.x, 0.0, "out to its side")
	assert_almost_eq(want.z, 0.0, 1e-3, "not toward the mouth yet")


func test_in_front_off_the_axis_it_heads_for_the_axis_first() -> void:
	var at := mouth * Vector3(3000.0, 0.0, 3500.0)
	var want := mouth.basis.inverse() * JumpRunPilot.wanted_velocity(at, mouth)
	assert_lt(want.x, 0.0, "toward the axis")
	assert_lt(want.z, 0.0, "toward the mouth")


func test_behind_the_mouth_it_goes_out_wide_and_round() -> void:
	var want := mouth.basis.inverse() * JumpRunPilot.wanted_velocity(mouth * Vector3(-100.0, 0.0, -20000.0), mouth)
	assert_lt(want.x, 0.0, "away from the cone, on its side")
	assert_gt(want.z, 0.0, "toward the front")


func test_thrust_is_per_axis_of_the_ship_against_the_speed_error() -> void:
	var ship := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3.ZERO)  # Nose along -X.
	var flat := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -3000.0))
	# On the axis 3 km out: it wants to go -Z, into the mouth.
	var t := JumpRunPilot.thrust(ship, Vector3.ZERO, flat)
	var world := ship.basis * Vector3(t)
	assert_gt(world.normalized().dot(Vector3(0, 0, -1)), 0.9, "pushes toward the waypoint")
	assert_eq(JumpRunPilot.thrust(ship, JumpRunPilot.wanted_velocity(Vector3.ZERO, flat), flat), Vector3i.ZERO,
			"none once at the wanted velocity")


func test_actions_press_one_of_each_pair() -> void:
	var a := JumpRunPilot.actions_for(Vector3i(1, 0, -1))
	assert_eq(a[0], PackedStringArray(["slide_right_full", "forward_full_thrust"]))
	assert_true("slide_up_full" in a[1] and "slide_down_full" in a[1] and "backward_full_thrust" in a[1])


func test_across_hyperspace_it_flies_at_the_beacon_at_the_limit() -> void:
	# 315 km at 300 m/s would take 17 minutes.
	var want := JumpRunPilot.crossing_velocity(Vector3(0, 900, 0), Vector3(0, 900, -300000))
	assert_almost_eq(want, Vector3(0, 0, -1500), Vector3.ONE * 1e-3, "hyperspace's 1.5 km/s")


func test_it_thrusts_against_sideways_drift_while_crossing() -> void:
	var want := JumpRunPilot.crossing_velocity(Vector3.ZERO, Vector3(0, 0, -300000))
	assert_eq(JumpRunPilot.thrust_toward(Transform3D(), Vector3(20, 0, -1000), want), Vector3i(-1, 0, -1))
