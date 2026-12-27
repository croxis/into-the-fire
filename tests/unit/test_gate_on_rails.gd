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
	assert_not_null(arrived, "it reached hyperspace whole (ship %d)" % id)
	if arrived:
		assert_not_null(arrived.rides.exit, "riding out of the blue pair")
		if arrived.rides.exit:
			# 200 m/s, plus what the pull adds while its nose is partway in
			# (600 m/s² for a few ticks); not 2.26 km/s more.
			assert_between(arrived.rides.exit.exit_speed, 200.0, 260.0, "its own speed, relative to the vortex")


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


## Proxima's gate, its vortex open: Proxima Station's orbit turns the gate's way
## at 0.9 m/s², 1.8 m over the 2 s ride, more than the 1 m the ride ends past
## the transition. Taken as a straight line, the ride fell short of the
## transition from about minute 54 and every ship was lost (bug 2026-12-25).
func _open_proxima_gate(from_tick: int) -> SpaceObject:
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var drive := _gate_drive(galaxy.zones.system_for_content(&"b5:proxima"))
	assert_not_null(drive)
	if drive == null:
		return null
	assert_true(drive.open(from_tick))
	var tick := from_tick
	while drive.jump_point() == null and tick < from_tick + 900:
		await Ticks.run(10, tick, 10)
		tick += 10
	assert_not_null(drive.jump_point(), "the gate's vortex opened")
	return drive.jump_point()


func test_a_ride_ends_past_the_transition_all_round_the_gates_orbit() -> void:
	var point: SpaceObject = await _open_proxima_gate(0)
	if point == null:
		return
	var hazard: VortexHazard = point.get_component(VortexHazard)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	System.find_for(point).add_ship(ship)
	var ephemeris := System.find_for(point).ephemeris
	var orbit := ceili(ephemeris.period_of(&"proxima_station") / NetworkTime.ticktime)
	assert_gt(orbit, 0)
	var worst := 0.0
	for i in 48:
		var tick := orbit * i / 48
		var frame := hazard.frame_at(tick).orthonormalized()
		var at := Transform3D(frame.basis, frame * Vector3(100, 0, -5))
		ship.rides.entry = null
		ship.rides.begin_entry(hazard, at, OrbitRails.velocity_of(point, tick) + frame.basis * Vector3(0, 0, -200), tick)
		for after in [0, EntryRide.LOST_TICKS]:  # Held at its end, it stays there.
			var end: int = ship.rides.entry.end_tick + after
			var depth := -(hazard.frame_at(end).affine_inverse() * ship.rides.entry.transform_at(end).origin).z
			worst = maxf(worst, absf(depth - hazard.transition_depth - EntryRide.PAST_TRANSITION))
	assert_lt(worst, 0.1, "metres off its place in the vortex, at worst")
	ship.rides.entry = null


func test_a_ship_rides_into_proximas_gate_after_an_hour() -> void:
	var tick := 60 * 60 * 60
	var point: SpaceObject = await _open_proxima_gate(tick)
	if point == null:
		return
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	while not timeline.is_open(tick) and tick < 60 * 60 * 60 + 1800:
		tick += 10
	await Ticks.run(1, tick)  # The world is at that tick.
	tick += 1
	var frame := (point.get_component(VortexHazard) as VortexHazard).frame_at(tick).orthonormalized()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.name = "Jumper"
	System.find_for(point).add_ship(fighter)
	fighter.place(Transform3D(frame.basis, frame * Vector3(0, 0, 300)))
	fighter.linear_velocity = OrbitRails.velocity_of(point, tick) + frame.basis * Vector3(0, 0, -200)
	var arrived := false
	for i in 40:
		await Ticks.run(10, tick, 10)
		tick += 10
		arrived = galaxy.zones.hyperspace().get_ships().any(func(s: Ship) -> bool: return s.name == "Jumper")
		if arrived:
			break
	assert_true(arrived, "it reached hyperspace, not lost at the end of its ride")
