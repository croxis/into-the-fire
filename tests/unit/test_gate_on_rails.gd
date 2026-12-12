extends GutTest
## A jump gate on rails (Ran's, beside Babylon 5, 2.26 km/s) carries its vortex
## along (owner, 2026-12-07): a ship flying in at its own speed rides in and
## reaches hyperspace whole, leaving at that speed, not 2.26 km/s more.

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


func test_a_ship_flies_into_a_moving_gates_vortex_and_reaches_hyperspace() -> void:
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var drive := _gate_drive(ran)
	assert_not_null(drive)
	if drive == null:
		return
	assert_true(drive.open(0))
	var tick := 0
	while (drive.jump_point() == null or not drive.jump_point().get_component(VortexTimeline).is_open(tick)) \
			and tick < 900:
		await Ticks.run(10, tick, 10)
		tick += 10
	var point := drive.jump_point()
	assert_not_null(point, "the gate's vortex opened")
	if point == null:
		return
	var drift := OrbitRails.velocity_of(point, tick)
	assert_almost_eq(drift.length(), 2764.7, 5.0, "it moves with the gate")
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.name = "Jumper"
	ran.add_ship(fighter)
	var frame := point.global_transform.orthonormalized()
	fighter.place(Transform3D(frame.basis, frame * Vector3(0, 0, 300)))  # Nose along -Z: in.
	fighter.linear_velocity = drift + frame.basis * Vector3(0, 0, -200)
	var id := fighter.ship_id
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
	assert_not_null(arrived, "it reached hyperspace whole (ship %d)" % id)
	if arrived:
		assert_not_null(arrived.ride, "riding out of the blue pair")
		if arrived.ride:
			# 200 m/s, plus what the pull adds while its nose is partway in
			# (600 m/s² for a few ticks); not 2.26 km/s more.
			assert_between(arrived.ride.exit_speed, 200.0, 260.0, "its own speed, relative to the vortex")


func test_the_approach_cue_reads_speed_relative_to_the_moving_vortex() -> void:
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var drive := _gate_drive(ran)
	assert_true(drive.open(0))
	var tick := 0
	while (drive.jump_point() == null or not drive.jump_point().get_component(VortexTimeline).is_open(tick)) \
			and tick < 900:
		await Ticks.run(10, tick, 10)
		tick += 10
	Ticks.excuse_jolt_job_pool(get_errors())
	var point := drive.jump_point()
	if point == null:
		fail_test("no vortex")
		return
	var drift := OrbitRails.velocity_of(point, tick)
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	ran.add_ship(fighter)
	var frame := point.global_transform.orthonormalized()
	fighter.place(Transform3D(frame.basis, frame * Vector3(0, 0, 1000)))
	fighter.linear_velocity = drift  # Keeping station 1 km off the mouth.
	var cues := VortexCue.cues_for(fighter, tick)
	assert_eq(cues.size(), 1)
	if cues.size() == 1:
		assert_eq(cues[0].prediction.crosses, INF, "holding station: never crosses")
	fighter.linear_velocity = drift + frame.basis * Vector3(0, 0, -200)
	cues = VortexCue.cues_for(fighter, tick)
	if cues.size() == 1:
		assert_almost_eq(cues[0].prediction.crosses, 5.0, 0.1, "1 km at 200 m/s")
