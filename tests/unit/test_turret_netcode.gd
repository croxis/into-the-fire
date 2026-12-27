extends GutTest
## Turret netcode: angles ride in the ship's snapshots (2 bytes each) and
## clients draw them blended, the short way round; a player's own turret is
## predicted (turned at once from their input) and corrected by the server's
## angles plus a replay of their inputs since, as a pilot's ship is.

var galaxy: Galaxy
var hyperion: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	hyperion = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = ea.faction_id


func _turret_capability(i := 1) -> TurretCapability:
	return (hyperion.get_node("Consoles/Turret%d" % i) as Console).get_capability(TurretCapability) as TurretCapability


func test_angles_survive_two_bytes_each() -> void:
	var turrets := hyperion.guns.turrets()
	assert_eq(turrets.size(), 10)
	turrets[0].traverse = -3.1
	turrets[0].elevation = 0.7
	turrets[9].traverse = 2.5
	var bytes := hyperion.guns.encode_turret_angles()
	assert_eq(bytes.size(), 40, "4 bytes a turret")
	var back := Guns.decode_turret_angles(bytes)
	assert_almost_eq(back[0], -3.1, 0.0001)
	assert_almost_eq(back[1], 0.7, 0.0001)
	assert_almost_eq(back[18], 2.5, 0.0001)


func test_blending_takes_the_short_way_round() -> void:
	var a := PackedFloat32Array([3.0, 0.1])
	var b := PackedFloat32Array([-3.0, 0.3])  # 0.28 rad apart across the back, not 6 the other way.
	var mid := SnapshotBuffer.blend_turret_angles(a, b, 0.5)
	assert_gt(absf(mid[0]), 3.0, "through pi, not through 0")
	assert_almost_eq(mid[1], 0.2, 0.0001)


func test_a_drawn_snapshot_turns_the_turrets() -> void:
	var angles := PackedFloat32Array()
	for i in 10:
		angles.append_array([0.5, 0.2])
	hyperion.guns.show_turret_angles(angles)
	var t := hyperion.guns.turrets()[3]
	assert_almost_eq(t.traverse, 0.5, 0.0001)
	assert_almost_eq(t.body.rotation.y, 0.5, 0.0001, "drawn")


func test_a_turret_gunned_here_is_left_to_its_prediction() -> void:
	var t := hyperion.guns.turrets()[0]
	t.predicted_here = true
	t.traverse = 1.0
	var angles := PackedFloat32Array()
	for i in 10:
		angles.append_array([-0.5, 0.0])
	hyperion.guns.show_turret_angles(angles)
	assert_eq(t.traverse, 1.0, "the gunner's own turret")
	assert_almost_eq(hyperion.guns.turrets()[1].traverse, -0.5, 0.0001, "the others follow the snapshot")


func test_a_gunners_turret_is_corrected_and_replays_its_inputs() -> void:
	var cap := _turret_capability()
	var t := cap.turret()
	var dt := NetworkTime.ticktime
	for tick in range(5, 11):
		cap._record(tick, Vector2(1, 0))  # Full traverse each tick, ticks 5 to 10.
	# The server applied up to tick 7 and had the turret at 0.2 rad.
	cap.receive_state(7, 0.2, 0.0)
	var per_tick := deg_to_rad(t.traverse_speed_deg) * dt
	assert_almost_eq(t.traverse, 0.2 + 3 * per_tick, 0.00001, "its angles, plus ticks 8, 9 and 10 again")
	assert_almost_eq(t.body.rotation.y, t.traverse, 0.00001, "drawn there")
	cap.receive_state(10, 0.5, 0.0)
	assert_almost_eq(t.traverse, 0.5, 0.00001, "nothing left to replay")


func test_a_turret_left_by_its_gunner_follows_snapshots_again() -> void:
	# Bug: predicted_here stayed true once the gunner stood up, so that client
	# skipped the turret in every snapshot and it froze there.
	var cap := _turret_capability()
	var t := cap.turret()
	t.predicted_here = true
	cap._record(5, Vector2(1, 0))
	cap._rollback_tick(NetworkTime.ticktime, 6, true)  # Nobody at the console.
	assert_false(t.predicted_here)
	assert_true(cap._inputs.is_empty(), "no stale inputs for the next gunner")


func test_the_pilots_own_state_carries_the_turret_angles() -> void:
	# Bug: the ship's pilot gets no snapshots of it (it predicts the ship), so
	# without angles in its own state, its turrets never turned on its screen.
	var turrets := hyperion.guns.turrets()
	turrets[2].traverse = 1.2
	var bytes := hyperion.guns.encode_turret_angles()
	turrets[2].traverse = 0.0
	hyperion._receive_state(10, hyperion.global_transform, Vector3.ZERO, Vector3.ZERO, false, -1, 0, bytes)
	assert_almost_eq(turrets[2].traverse, 1.2, 0.0001)
