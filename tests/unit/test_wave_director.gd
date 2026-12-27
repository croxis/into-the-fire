extends GutTest
## PvE waves (owner, 2026-12-07): each wave brings more Raider fighters, and from
## wave 3 every third wave a carrier too; they come out of the jump gate's blue
## exit vortex, opened by script (no hyperspace). The next wave comes 60 s
## after the last Raider is gone, or 5 minutes after the wave came.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func test_wave_sizes_follow_the_owners_curve() -> void:
	var rules := WaveRules.new()
	assert_eq([rules.fighters_in(1), rules.fighters_in(2), rules.fighters_in(5)], [3, 4, 7], "2 + N")
	var carriers := []
	for w in range(1, 10):
		carriers.append(rules.carriers_in(w))
	assert_eq(carriers, [0, 0, 1, 0, 0, 1, 0, 0, 1], "from wave 3, every third")


func test_pve_has_waves_of_raiders() -> void:
	var pve := load(Content.path_of(&"b5:pve")) as Scenario
	assert_not_null(pve.waves)
	var factions := ScenarioLoader.build_factions(pve)
	assert_not_null(factions.find_by_name(pve.waves.faction), "the Raiders")
	assert_null(factions.find_by_name("Raider Wing"), "no wing faction: the director orders its own pilots")


func test_a_scenario_without_waves_has_no_director() -> void:
	galaxy.scenario_id = &"b5:pvp"
	assert_true(galaxy.start_new_world())
	assert_null(galaxy.waves)


## Builds PvE with quick waves; returns its director.
func _build(first_seconds := 0.0) -> WaveDirector:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world())
	var director := galaxy.waves
	assert_not_null(director, "PvE has waves")
	if director:
		director.rules.first_wave_seconds = first_seconds
		director.next_wave_tick = 0
		director.rules.break_seconds = 1.0
	return director


## Runs ticks from [param first] until [param director] sends wave
## [param wave], at most [param limit]. Returns the next tick.
func _run_until_wave(director: WaveDirector, wave: int, first: int, limit := 900) -> int:
	var tick := first
	while director.wave < wave and tick < first + limit:
		await Ticks.run(10, tick, 10)
		tick += 10
	return tick


func test_the_first_wave_comes_out_of_the_gates_exit() -> void:
	var director := _build()
	if director == null:
		return
	await _run_until_wave(director, 1, 0)
	assert_eq(director.wave, 1)
	var raiders := director.enemies()
	assert_eq(raiders.size(), director.rules.fighters_in(1))
	var drive := director.gate()
	var point := drive.jump_point()
	assert_not_null(point, "the gate's vortex")
	if point == null:
		return
	assert_true((point.get_component(JumpVortex) as JumpVortex).is_exit(), "a blue exit")
	var side := galaxy.factions.find_by_name("Raiders")
	for ship in raiders:
		assert_eq(ship.faction, side, ship.name)
		assert_not_null(ship.rides.exit, ship.name + " rides out of the vortex")
		assert_lt(ship.global_position.distance_to(point.global_position), 12000.0, ship.name + " in it")
		var pilot := ship.get_node("Consoles/Cockpit").occupant as Character
		assert_not_null(pilot, ship.name + " has a pilot")
		if pilot:
			assert_eq(pilot.faction_id, side.faction_id)
			assert_true(director.is_own_pilot(pilot), pilot.name + ": one the director made")


func test_the_next_wave_comes_after_a_break_once_the_last_is_gone() -> void:
	var director := _build()
	if director == null:
		return
	director.gate().recharge_seconds = 0.0  # The break alone (the gate's wait: the test below).
	var tick := await _run_until_wave(director, 1, 0)
	var arrived := director.wave_tick
	assert_eq(director.next_wave_tick, arrived + roundi(director.rules.max_wave_seconds * 60.0),
			"at most five minutes")
	for ship in director.enemies():
		ship.destroy()
	await Ticks.run(WaveDirector.COUNT_EVERY, tick, 10)
	assert_between(director.next_wave_tick, tick + 60, tick + WaveDirector.COUNT_EVERY + 60,
			"a second's break after the last is gone (counted every half second)")


func test_a_wave_cleared_fast_waits_for_the_gate_and_the_countdown_says_so() -> void:
	# The gate closes when idle and then recharges (2 minutes in play; short
	# here). A wave due before it's ready comes once it is, and next_wave_tick
	# (the HUD countdown) says when: never due while the gate would refuse.
	var director := _build()
	if director == null:
		return
	var drive := director.gate()
	drive.recharge_seconds = 3.0
	(drive.object.get_component(JumpGateControl) as JumpGateControl).idle_close_seconds = 1.0
	var tick := await _run_until_wave(director, 1, 0)
	for ship in director.enemies():
		ship.destroy()
	var waited := false
	var due_while_refused := -1
	var closed_due := -1  # The countdown's due tick once the gate has started closing.
	var rose := false
	while director.wave < 2 and tick < 1800:
		await Ticks.run(10, tick, 10)
		tick += 10
		var last := tick - 1
		if drive.recharge_left(last) > 0:
			waited = true
			if last >= director.next_wave_tick and due_while_refused < 0:
				due_while_refused = last
		if drive.target == TimedEffect.Target.CLOSED and director.wave == 1 and director.next_wave_tick > last:
			rose = rose or (closed_due >= 0 and director.next_wave_tick > closed_due)
			closed_due = director.next_wave_tick
	assert_false(rose, "once the gate is closing the countdown only runs down, even while its vortex collapses")
	assert_true(waited, "the break ended while the gate was recharging")
	assert_eq(due_while_refused, -1, "the countdown never says due while the gate refuses")
	assert_eq(director.wave, 2, "the second wave came through once the gate was ready")
	assert_eq(director.enemies().size(), director.rules.fighters_in(2))


func test_a_carrier_wave_brings_a_crewed_carrier() -> void:
	var director := _build()
	if director == null:
		return
	director.wave = 2  # The next is the third: a carrier.
	await _run_until_wave(director, 3, 0)
	var carriers := director.enemies().filter(func(s: Ship) -> bool: return s.is_capital)
	assert_eq(carriers.size(), 1)
	assert_eq(director.enemies().size(), 1 + director.rules.fighters_in(3), "a carrier and its fighters")
	if carriers.is_empty():
		return
	var carrier: Ship = carriers[0]
	assert_eq(carrier.faction, galaxy.factions.find_by_name("Raiders"))
	assert_not_null(carrier.get_node("Consoles/Bridge").occupant, "a captain, who launches fighters")
	assert_not_null(carrier.get_node("Consoles/DeckControl").occupant)
	var turrets := CrewConsoles.consoles_of(carrier).filter(
			func(c: Console) -> bool: return c.get_capability(TurretCapability) != null)
	assert_eq(turrets.size(), 4)
	for turret: Console in turrets:
		assert_not_null(turret.occupant, "a gunner at %s" % turret.name)
		if turret.occupant:
			assert_false(director.is_own_pilot(turret.occupant), "who stays, not sent to attack")
	assert_eq(carrier.get_crew().size(), 2 + turrets.size() + director.rules.pilots_per_carrier, "pilots to launch")
	var pilots := carrier.get_crew().filter(func(c: Character) -> bool: return director.is_own_pilot(c))
	assert_eq(pilots.size(), director.rules.pilots_per_carrier,
			"its passengers are the director's pilots; captain and deck officer aren't")


func test_a_broad_hull_starts_shallower_clear_of_the_wall() -> void:
	var hazard := VortexHazard.new()
	autofree(hazard)
	assert_eq(WaveDirector.clear_depth(hazard, Vector2.ZERO, 10.0), hazard.transition_depth, "a fighter")
	var depth := WaveDirector.clear_depth(hazard, Vector2.ZERO, 600.0)
	assert_lt(depth, hazard.transition_depth)
	assert_gte(hazard.wall_distance(Vector3(0, 0, -depth)), 600.0, "clear of the wall")


func test_arrivals_ride_out_alive_at_the_exit_speed() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	var point := director.gate().jump_point()
	await Ticks.run(150, tick, 10)  # The 1.5 s ride and a bit.
	var raiders := director.enemies()
	assert_eq(raiders.size(), director.rules.fighters_in(1), "none touched the wall")
	for ship in raiders:
		var relative := ship.linear_velocity - point.linear_velocity
		assert_almost_eq(relative.length(), director.rules.exit_speed, 50.0,
				ship.name + " leaves at the exit speed, relative to the vortex")



func test_arrivals_reach_clients_with_their_ride() -> void:
	# Ships are shown to clients at a fog refresh (interest management); the
	# ride is spawn data, so it must be set by the first refresh that shows them.
	var director := _build()
	if director == null:
		return
	var rides := {}
	galaxy.interest_refreshed.connect(func() -> void:
			for ship in director.enemies():
				if not rides.has(ship.name):
					rides[ship.name] = not ship.ride_data.is_empty())
	await _run_until_wave(director, 1, 0)
	assert_eq(rides.size(), director.rules.fighters_in(1))
	for ship_name in rides:
		assert_true(rides[ship_name], ship_name + " had its ride when first shown")


func test_a_gate_and_wave_ships_are_checked() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var pve := (load(registry.path_of(&"b5:pve")) as Scenario).duplicate(true) as Scenario
	pve.waves.faction = "Pirates"
	pve.waves.fighter_id = &"b5:ran"
	var errors := ScenarioLoader.validate(pve, registry)
	assert_has(errors, "waves: unknown faction 'Pirates'")
	assert_has(errors, "waves: 'b5:ran' is not a ship")

func test_the_gates_vortex_moves_with_the_gate() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	var gate := director.gate().object
	var point := director.gate().jump_point()
	var apart := point.global_position - gate.global_position
	await Ticks.run(60, tick, 10)
	assert_almost_eq(point.global_position - gate.global_position, apart, Vector3.ONE * 1.0,
			"a second on, still at the gate's mouth (they move 2.26 km/s)")


func test_arrivals_keep_with_babylon_5() -> void:
	var director := _build()
	if director == null:
		return
	var tick := await _run_until_wave(director, 1, 0)
	await Ticks.run(150, tick, 10)
	for ship in director.enemies():
		assert_lt(ship.relative_velocity().length(), director.rules.exit_speed + 50.0,
				ship.name + ": out at its exit speed relative to B5, not 2.26 km/s off it")
