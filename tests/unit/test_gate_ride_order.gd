extends GutTest
## A ship riding into a moving gate's vortex reaches hyperspace whichever runs
## first in a tick: the ship (its ride places it where it is after the tick) or
## the vortex's hazard (VortexHazard.server_tick). In play the ship is usually
## older than the vortex, so it ticks first; on rails beside Babylon 5 the
## vortex moves 37.6 m a tick, far more than the ride's 1 m past the
## transition (lag run 2026-12-07: "lost in the jump vortex").

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _gate_drive(system: System) -> JumpDrive:
	for o in system.get_objects():
		var drive: JumpDrive = o.get_component(JumpDrive)
		if drive and not o is Ship:
			return drive
	return null


func test_a_ship_older_than_the_vortex_rides_into_hyperspace() -> void:
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var drive := _gate_drive(ran)
	assert_not_null(drive)
	if drive == null:
		return
	# Made before the gate opens: it ticks before the vortex's hazard does.
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.name = "Jumper"
	ran.add_ship(fighter)
	var mouth := drive.object.get_node("VortexMouth") as Node3D
	fighter.place(Transform3D(mouth.global_basis.orthonormalized(), mouth.global_transform * Vector3(0, 0, 20000)))
	fighter.linear_velocity = OrbitRails.velocity_of(drive.object, 0)
	fighter.freeze = true  # Parked until the vortex is open.
	assert_true(drive.open(0))
	var tick := 0
	while (drive.jump_point() == null or not drive.jump_point().get_component(VortexTimeline).is_open(tick)) \
			and tick < 900:
		fighter.place(Transform3D(mouth.global_basis.orthonormalized(), mouth.global_transform * Vector3(0, 0, 20000)))
		await Ticks.run(10, tick, 10)
		tick += 10
	var point := drive.jump_point()
	assert_not_null(point, "the gate's vortex opened")
	if point == null:
		return
	var drift := OrbitRails.velocity_of(point, tick)
	var frame := (point.get_component(VortexHazard) as VortexHazard).frame_at(tick).orthonormalized()
	fighter.freeze = false
	fighter.place(Transform3D(frame.basis, frame * Vector3(0, 0, 300)))
	fighter.linear_velocity = drift + frame.basis * Vector3(0, 0, -200)
	var arrived: Ship = null
	for i in 40:
		await Ticks.run(10, tick, 10)
		tick += 10
		for ship in galaxy.zones.hyperspace().get_ships():
			if ship.name == "Jumper":
				arrived = ship
		if arrived:
			break
	Ticks.excuse_jolt_job_pool(get_errors())
	assert_not_null(arrived, "it reached hyperspace, not lost at the end of its ride")
