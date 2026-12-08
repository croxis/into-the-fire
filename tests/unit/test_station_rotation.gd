extends GutTest
## Babylon 5's rotating section turns with time, not frame by frame: its angle
## is worked out from the server tick, so the server and every client show the
## same angle for the same moment (a client at the moment it draws the station).
## Accumulated each frame on each machine, and synced once a second, the angles
## drifted apart, and a ship held by a launch arm was shown off its arm.

const DT := 1.0 / 60.0

## The rotation script (no class_name), loaded at run time rather than preloaded.
var ROTATION: Script


func before_all() -> void:
	ROTATION = load("res://ships/earth alliance/babylon 5/rotation.gd")


func test_the_angle_is_a_function_of_server_time() -> void:
	var a: float = ROTATION.angle_at(0.3, 0.75, 1234.5, DT)
	var b: float = ROTATION.angle_at(0.3, 0.75, 1234.5, DT)
	assert_eq(a, b, "the same tick, the same angle, on any machine")
	assert_almost_eq(ROTATION.angle_at(0.3, 0.75, 0.0, DT), 0.3, 1e-9, "where the scene puts it at tick 0")


func test_it_turns_at_its_rpm() -> void:
	# 0.75 turns a minute: once round in 80 s, 4800 ticks.
	var start: float = ROTATION.angle_at(0.0, 0.75, 0.0, DT)
	var quarter: float = ROTATION.angle_at(0.0, 0.75, 1200.0, DT)
	assert_almost_eq(absf(angle_difference(start, quarter)), PI / 2.0, 1e-6)
	var round_trip: float = ROTATION.angle_at(0.0, 0.75, 4800.0, DT)
	assert_almost_eq(angle_difference(start, round_trip), 0.0, 1e-6)


func test_the_angle_is_no_longer_synced() -> void:
	# Worked out from time on each machine: sending it would only snap it.
	var station: Node = autofree(Content.instantiate(&"b5:babylon_5"))
	var sync: MultiplayerSynchronizer = station.get_node("rotation/MultiplayerSynchronizer")
	var config := sync.replication_config
	for path in config.get_properties():
		assert_ne(String(path), ".:rotation")
	assert_true(config.has_property(NodePath(".:rpm")), "its speed still is")
	assert_true(config.property_get_spawn(NodePath(".:rpm")))
	assert_eq(config.property_get_replication_mode(NodePath(".:rpm")), SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)


func test_on_the_title_screen_it_turns_without_a_game() -> void:
	# No game is hosted on the title screen, so no ticks: the clock-driven
	# angle would stand still. free_running turns it by frame time instead.
	var section: MeshInstance3D = autofree(ROTATION.new())
	section.free_running = true
	add_child(section)
	var start := section.rotation.z
	section._process(20.0)  # A quarter turn at 0.75 rpm.
	assert_almost_eq(absf(angle_difference(start, section.rotation.z)), PI / 2.0, 1e-6)


# Its hull turns in Jolt (not teleported each frame), so ships touching it are
# carried along and aren't flung off ----------------------------------------

const Ticks := preload("res://tests/unit/ticks.gd")
const SPIN := 0.75 * TAU / 60.0  # rad/s at 0.75 rpm.


## Babylon 5 in Ran, on its rails or (an empty [param body]) at the origin.
func _b5_in_ran(body: StringName) -> Ship:
	var stepper := ZoneStepper.new()
	add_child_autofree(stepper)
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	stepper.add_zone(system)
	var b5 := Content.instantiate(&"b5:babylon_5") as Ship
	(b5.get_component(OrbitRails) as OrbitRails).body_id = body
	system.add_station(b5)
	return b5


func _turning_hull(b5: Ship) -> Array[PhysicsBody3D]:
	var hull: Array[PhysicsBody3D] = []
	hull.assign(b5.get_node("rotation").find_children("*", "PhysicsBody3D", true, false))
	return hull


func _assert_hull_turns(b5: Ship, velocity: Vector3) -> void:
	var hull := _turning_hull(b5)
	assert_eq(hull.size(), 2, "Main_Cylinder and Neck_Section")
	var axis := b5.global_basis.z.normalized()
	for body in hull:
		var spin: Vector3 = PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		assert_almost_eq(spin, axis * SPIN, Vector3.ONE * 1e-4, "%s turns at 0.75 rpm about the long axis" % body.get_parent().name)
		var moving: Vector3 = PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		assert_almost_eq(moving, velocity, Vector3.ONE * 60.0, "%s moves with the station" % body.get_parent().name)


func test_off_rails_its_hull_turns_in_jolt() -> void:
	var b5 := _b5_in_ran(&"")
	await Ticks.run(5, 100)
	_assert_hull_turns(b5, Vector3.ZERO)
	Ticks.excuse_jolt_job_pool(get_errors())


func test_on_rails_its_hull_turns_and_rides_in_jolt() -> void:
	var b5 := _b5_in_ran(&"babylon_5")
	await Ticks.run(5, 100)
	_assert_hull_turns(b5, b5.motion_velocity())
	Ticks.excuse_jolt_job_pool(get_errors())
