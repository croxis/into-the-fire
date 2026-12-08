extends GutTest
## PvE Raiders attack Babylon 5 (owner, 2026-12-06/07): each wave's pilots are
## ordered to intercept it from the gate 35 km out, then fight whatever is
## nearest (defenders or B5 itself), keeping their standoff from B5's hull.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _build() -> WaveDirector:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world())
	var director := galaxy.waves
	if director:
		director.next_wave_tick = 0
	return director


func _run_until_wave(director: WaveDirector, wave: int, first: int, limit := 900) -> int:
	var tick := first
	while director.wave < wave and tick < first + limit:
		await Ticks.run(10, tick, 10)
		tick += 10
	Ticks.excuse_jolt_job_pool(get_errors())
	return tick


func _babylon_5() -> Ship:
	for o in galaxy.zones.system_for_content(&"b5:ran").get_objects():
		if o.name == "Babylon 5":
			return o as Ship
	return null


func _pilot_of(ship: Ship) -> Character:
	return ship.get_node("Consoles/Cockpit").occupant as Character


func test_a_fighter_stands_off_from_a_big_hulls_surface() -> void:
	var director := _build()
	if director == null:
		return
	var b5 := _babylon_5()
	assert_gt(AiPilot.reach_of(b5), 1000.0, "kilometres of station")
	await _run_until_wave(director, 1, 0)
	var raider: Ship = director.enemies()[0]
	assert_eq(AiPilot.reach_of(raider), 0.0, "a fighter: from its origin")


func test_each_raider_is_ordered_to_attack_babylon_5() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	await Ticks.run(WaveDirector.COUNT_EVERY, tick, 10)
	tick += WaveDirector.COUNT_EVERY
	var b5 := _babylon_5()
	var board := galaxy.state.objectives
	for ship in director.enemies():
		var pilot := _pilot_of(ship)
		var orders := board.assigned_to(pilot.pilot_id)
		assert_eq(orders.size(), 1, ship.name + " has its order")
		if orders.is_empty():
			continue
		var order: Objective = orders[0]
		assert_eq(order.type, Objective.Type.INTERCEPT)
		assert_eq(order.params.get("contact_ship_id"), b5.ship_id, "Babylon 5")
		assert_lt((order.params.get("position") as Vector3).distance_to(b5.global_position), 2500.0,
				"where it is (re-aimed as it orbits)")
	Ticks.excuse_jolt_job_pool(get_errors())


func test_raiders_close_on_babylon_5() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	var b5 := _babylon_5()
	var raider: Ship = director.enemies()[0]
	var start := raider.global_position.distance_to(b5.global_position)
	await Ticks.run(1200, tick, 10)  # 20 s.
	Ticks.excuse_jolt_job_pool(get_errors())
	assert_true(is_instance_valid(raider), "still flying")
	if is_instance_valid(raider):
		var now := raider.global_position.distance_to(b5.global_position)
		assert_lt(now, start - 3000.0, "from %.0f m to %.0f m: heading in" % [start, now])


func test_a_dead_pilots_order_is_cancelled() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	await Ticks.run(WaveDirector.COUNT_EVERY, tick, 10)
	tick += WaveDirector.COUNT_EVERY
	var raider: Ship = director.enemies()[0]
	var order: Objective = galaxy.state.objectives.assigned_to(_pilot_of(raider).pilot_id)[0]
	raider.destroy()
	await Ticks.run(WaveDirector.COUNT_EVERY, tick, 10)
	Ticks.excuse_jolt_job_pool(get_errors())
	assert_eq(order.state, Objective.State.CANCELLED)
