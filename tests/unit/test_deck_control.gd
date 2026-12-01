extends GutTest
## Deck control (slice 1, owner 2026-11-30): a carrier's bays take one ship at
## a time; docking needs a clearance naming a bay, given first come first
## served; a bay rests COOLDOWN_TICKS after a ship leaves it; launches wait
## for a free bay instead of failing.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var zeta: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	zeta = galaxy.factions.create("Zeta Wing", true, true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _hyperion() -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	return carrier


func _fighter(at := Vector3(0, 0, 3000)) -> Ship:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = zeta.faction_id
	fighter.spawn_crew(Character.pilot_data("Alpha %d" % fighter.ship_id, zeta.faction_id, 0,
			galaxy.ids.next_pilot()))
	fighter.place(Transform3D(Basis(), at))
	return fighter


func _bay_middle(area: Area3D) -> Vector3:
	return (area.get_child(0) as Node3D).global_position


func test_the_hyperions_bays_are_its_lanes_and_b5_has_one() -> void:
	var hyperion := _hyperion()
	var names := hyperion.deck.lanes().map(func(a: Area3D) -> String: return String(a.name))
	assert_eq(names, ["Bay1", "Bay2", "Bay3"], "its launch bays dock too")
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	system.add_ship(b5)
	assert_eq(b5.deck.lanes().size(), 1)
	assert_eq(b5.deck.lanes()[0].name, &"Area3DDockRotate", "the main bay; the root port is for capitals")


func test_a_clearance_names_a_bay_and_the_fourth_ship_waits() -> void:
	var hyperion := _hyperion()
	var lanes: Array = []
	for i in 3:
		lanes.append(hyperion.deck.request_dock(_fighter()))
	assert_does_not_have(lanes, null)
	assert_eq(lanes.size(), 3)
	assert_ne(lanes[0], lanes[1], "one ship a bay")
	assert_ne(lanes[1], lanes[2])
	var fourth := _fighter()
	assert_null(hyperion.deck.request_dock(fourth), "every bay is held")
	assert_eq(hyperion.deck.place_in_queue(fourth), 1)


func test_asking_again_keeps_the_same_bay() -> void:
	var hyperion := _hyperion()
	var fighter := _fighter()
	var lane := hyperion.deck.request_dock(fighter)
	assert_eq(hyperion.deck.request_dock(fighter), lane)
	assert_eq(hyperion.deck.cleared_lane(fighter), lane)


func test_the_queue_gets_a_bay_when_a_clearance_ends() -> void:
	var hyperion := _hyperion()
	var first: Array[Ship] = [_fighter(), _fighter(), _fighter()]
	for f in first:
		hyperion.deck.request_dock(f)
	var waiting := _fighter()
	hyperion.deck.request_dock(waiting)
	var freed := hyperion.deck.cleared_lane(first[1])
	first[1].queue_free()  # Destroyed on the way in: its bay goes to the next.
	await wait_physics_frames(1)
	hyperion.deck.update(10)
	assert_eq(hyperion.deck.cleared_lane(waiting), freed)
	assert_eq(hyperion.deck.place_in_queue(waiting), 0)


func test_a_clearance_lapses() -> void:
	var hyperion := _hyperion()
	var fighter := _fighter()
	hyperion.deck.request_dock(fighter)
	hyperion.deck.update(DeckControl.CLEARANCE_TICKS + 1)
	assert_null(hyperion.deck.cleared_lane(fighter))


func test_a_bay_takes_only_the_ship_cleared_for_it() -> void:
	var hyperion := _hyperion()
	var cleared := _fighter()
	var lane := hyperion.deck.request_dock(cleared)
	var other := hyperion.deck.lanes().filter(func(a: Area3D) -> bool: return a != lane)[0] as Area3D
	var stranger := _fighter()
	stranger.linear_velocity = hyperion.linear_velocity
	assert_eq(DockingPolicy.refusal(hyperion, stranger, lane), "no clearance")
	cleared.linear_velocity = hyperion.linear_velocity
	assert_string_contains(DockingPolicy.refusal(hyperion, cleared, other), "cleared for")
	assert_eq(DockingPolicy.refusal(hyperion, cleared, lane), "")
	assert_eq(DockingPolicy.try_dock(hyperion, cleared, lane), "", "docks in its own bay")


func test_a_bay_rests_after_a_ship_leaves_it() -> void:
	var hyperion := _hyperion()
	var bay: Area3D = hyperion.deck.lanes()[0]
	var fighter := _fighter(_bay_middle(bay))
	fighter.freeze = true  # Stays put while it is "in the bay".
	await Ticks.run(16, 100)  # One deck update, at tick 105: something inside.
	assert_false(hyperion.deck.may_launch_from(bay), "busy while a ship is inside")
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 3000)))
	await Ticks.run(16, 200)  # Seen gone at tick 210.
	assert_false(hyperion.deck.may_launch_from(bay), "resting")
	hyperion.deck.update(210 + DeckControl.COOLDOWN_TICKS)
	assert_true(hyperion.deck.may_launch_from(bay), "free once the cooldown is over")
	Ticks.excuse_jolt_job_pool(get_errors())


func test_launches_skip_a_bay_held_for_docking() -> void:
	var hyperion := _hyperion()
	for i in 2:
		hyperion.deck.request_dock(_fighter())
	var free_lane: Area3D = hyperion.deck.lanes().filter(
			func(a: Area3D) -> bool: return hyperion.deck.may_launch_from(a))[0]
	for i in 3:
		var spawn := hyperion.find_free_spawner()
		assert_eq(spawn.size(), 2)
		if spawn.size() == 2:
			assert_almost_eq(spawn[1], free_lane.global_position, Vector3.ONE * 0.01, "only the free bay")
	hyperion.deck.request_dock(_fighter())
	assert_eq(hyperion.find_free_spawner(), [], "all three held")


func test_a_player_waits_for_a_bay_and_launches_when_one_frees() -> void:
	var hyperion := _hyperion()
	var held: Array[Ship] = []
	for i in 3:
		held.append(_fighter())
		hyperion.deck.request_dock(held[i])
	var player := hyperion.spawn_crew(Character.pilot_data("Test Player", zeta.faction_id, 0,
			galaxy.ids.next_pilot(), 7))
	assert_true(player.is_player())
	assert_eq(ShipLaunch.launch_player(hyperion, 7, galaxy.ids), "", "not refused: waiting")
	assert_eq(hyperion.deck.launches_waiting(), 1)
	held[0].queue_free()
	await wait_physics_frames(1)
	hyperion.deck.update(20)
	assert_eq(hyperion.deck.launches_waiting(), 0, "launched")
	assert_false(player in hyperion.get_crew() and not player.is_queued_for_deletion(), "out of the carrier")


func test_until_comms_a_player_entering_a_free_bay_is_cleared() -> void:
	var hyperion := _hyperion()
	var bay: Area3D = hyperion.deck.lanes()[1]
	var fighter := _fighter(_bay_middle(bay))
	assert_true(hyperion.deck.clear_on_entry(fighter, bay))
	assert_eq(hyperion.deck.cleared_lane(fighter), bay)
	var next := _fighter()
	hyperion.deck.request_dock(next)
	hyperion.deck.request_dock(_fighter())
	var queued := _fighter()
	hyperion.deck.request_dock(queued)  # All held now: one waits.
	var late := _fighter(_bay_middle(hyperion.deck.lanes()[0]))
	assert_false(hyperion.deck.clear_on_entry(late, hyperion.deck.lanes()[0]), "no jumping the queue")


# Review fixes ----------------------------------------------------------------

func test_a_clearance_holds_while_its_ship_is_in_the_bay() -> void:
	# Slowing down inside the bay must not cost the ship its clearance (it then
	# blocked its own bay and could never be cleared again).
	var hyperion := _hyperion()
	var fighter := _fighter()
	var lane := hyperion.deck.request_dock(fighter)
	fighter.place(Transform3D(Basis(), _bay_middle(lane)))
	fighter.freeze = true
	fighter.linear_velocity = Vector3(0, 0, 80)  # Too fast to dock, so it stays.
	await Ticks.run(2, 1)
	hyperion.deck.update(DeckControl.CLEARANCE_TICKS + 100)
	assert_eq(hyperion.deck.cleared_lane(fighter), lane)
	Ticks.excuse_jolt_job_pool(get_errors())


func test_a_released_clearance_goes_to_the_next() -> void:
	var hyperion := _hyperion()
	var held: Array[Ship] = [_fighter(), _fighter(), _fighter()]
	for f in held:
		hyperion.deck.request_dock(f)
	var waiting := _fighter()
	hyperion.deck.request_dock(waiting)
	var lane := hyperion.deck.cleared_lane(held[2])
	hyperion.deck.release(held[2])  # Its order changed.
	hyperion.deck.update(5)
	assert_eq(hyperion.deck.cleared_lane(waiting), lane)
	hyperion.deck.release(waiting)
	assert_eq(hyperion.deck.place_in_queue(waiting), 0)


func test_waiting_players_launch_one_bay_at_a_time() -> void:
	# Two waiting and one free bay: a ship just launched isn't in its bay for
	# physics yet, so both used to launch into it.
	var hyperion := _hyperion()
	var held: Array[Ship] = [_fighter(), _fighter(), _fighter()]
	for f in held:
		hyperion.deck.request_dock(f)
	for i in 2:
		hyperion.spawn_crew(Character.pilot_data("Player %d" % i, zeta.faction_id, 0, galaxy.ids.next_pilot(), 10 + i))
		ShipLaunch.launch_player(hyperion, 10 + i, galaxy.ids)
	assert_eq(hyperion.deck.launches_waiting(), 2)
	hyperion.deck.release(held[0])
	hyperion.deck.update(5)
	assert_eq(hyperion.deck.launches_waiting(), 1, "one launched")
	hyperion.deck.update(6)
	assert_eq(hyperion.deck.launches_waiting(), 1, "its bay is busy: the other waits")


func test_a_disconnected_player_stops_waiting() -> void:
	var hyperion := _hyperion()
	for i in 3:
		hyperion.deck.request_dock(_fighter())
	var player := hyperion.spawn_crew(Character.pilot_data("Gone", zeta.faction_id, 0, galaxy.ids.next_pilot(), 9))
	ShipLaunch.launch_player(hyperion, 9, galaxy.ids)
	player.player_connected = false
	hyperion.deck.update(5)
	assert_eq(hyperion.deck.launches_waiting(), 0)
	assert_true(player in hyperion.get_crew(), "still aboard, not launched")
