extends GutTest
## Deck control (slice 1, owner 2026-11-30): a carrier's bays take one ship at
## a time; docking needs a clearance naming a bay, given first come first
## served; a bay rests COOLDOWN_TICKS after a ship leaves it; launches wait
## for a free bay instead of failing.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _hyperion() -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	return carrier


func _fighter(at := Vector3(0, 0, 3000), peer := 0) -> Ship:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = aircrew.faction_id
	fighter.spawn_crew(Character.pilot_data("Alpha %d" % fighter.ship_id, aircrew.faction_id, peer,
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
	assert_eq(b5.deck.lanes()[0].name, &"Main Docking Bay", "the main bay; the root port is for capitals")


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
	var player := hyperion.spawn_crew(Character.pilot_data("Test Player", aircrew.faction_id, 0,
			galaxy.ids.next_pilot(), 7))
	assert_true(player.is_player())
	assert_eq(ShipLaunch.launch_player(hyperion, 7, galaxy.ids), "", "not refused: waiting")
	assert_eq(hyperion.deck.launches_waiting(), 1)
	held[0].queue_free()
	await wait_physics_frames(1)
	hyperion.deck.update(20)
	assert_eq(hyperion.deck.launches_waiting(), 0, "launched")
	assert_false(player in hyperion.get_crew() and not player.is_queued_for_deletion(), "out of the carrier")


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
		hyperion.spawn_crew(Character.pilot_data("Player %d" % i, aircrew.faction_id, 0, galaxy.ids.next_pilot(), 10 + i))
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
	var player := hyperion.spawn_crew(Character.pilot_data("Gone", aircrew.faction_id, 0, galaxy.ids.next_pilot(), 9))
	ShipLaunch.launch_player(hyperion, 9, galaxy.ids)
	player.player_connected = false
	hyperion.deck.update(5)
	assert_eq(hyperion.deck.launches_waiting(), 0)
	assert_true(player in hyperion.get_crew(), "still aboard, not launched")


# Controller (slice 2, owner 2026-11-30) ----------------------------------------

func _controller(hyperion: Ship, player := true) -> Character:
	var c := hyperion.spawn_crew(Character.pilot_data("Controller", aircrew.faction_id, 0, galaxy.ids.next_pilot(),
			20 if player else 0, 5))
	if c.current_console:
		c.current_console.vacate(c)
	var console := hyperion.get_node("Consoles/DeckControl") as Console
	console.vacate()
	assert_true(console.occupy(c))
	return c


func test_the_carriers_have_a_deck_console() -> void:
	var hyperion := _hyperion()
	assert_eq(hyperion.deck.deck_consoles().size(), 1)
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	system.add_ship(b5)
	assert_eq(b5.deck.deck_consoles().size(), 1)
	var console: Console = b5.deck.deck_consoles()[0]
	assert_eq(console.min_rank, 3)
	assert_not_null(console.hud_scene)


func test_nobody_or_an_npc_at_the_console_is_automatic() -> void:
	var hyperion := _hyperion()
	assert_false(hyperion.deck.is_manual())
	_controller(hyperion, false)
	assert_false(hyperion.deck.is_manual(), "an NPC controller grants by itself")
	assert_not_null(hyperion.deck.request_dock(_fighter()))


func test_a_player_controller_approves_each_docking() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	assert_true(hyperion.deck.is_manual())
	var fighter := _fighter()
	assert_null(hyperion.deck.request_dock(fighter), "waits for the controller")
	hyperion.deck.update(5)
	assert_null(hyperion.deck.cleared_lane(fighter), "not granted by itself")
	assert_eq(hyperion.deck.approve_dock(fighter.ship_id), "")
	assert_not_null(hyperion.deck.cleared_lane(fighter), "the nearest free bay")
	assert_eq(hyperion.deck.place_in_queue(fighter), 0)


func test_a_denied_ship_is_refused_for_30_seconds() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	var fighter := _fighter()
	hyperion.deck.request_dock(fighter)
	hyperion.deck.update(100)
	assert_eq(hyperion.deck.deny_dock(fighter.ship_id), "")
	assert_null(hyperion.deck.request_dock(fighter))
	assert_eq(hyperion.deck.place_in_queue(fighter), 0, "not even queued")
	hyperion.deck.update(100 + DeckControl.DENY_TICKS)
	hyperion.deck.request_dock(fighter)
	assert_eq(hyperion.deck.place_in_queue(fighter), 1, "may ask again")


func test_the_controller_reorders_the_queue() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	var a := _fighter()
	var b := _fighter()
	hyperion.deck.request_dock(a)
	hyperion.deck.request_dock(b)
	assert_eq(hyperion.deck.move_dock(b.ship_id, -1), "")
	assert_eq(hyperion.deck.place_in_queue(b), 1)
	assert_eq(hyperion.deck.place_in_queue(a), 2)


func test_launches_wait_for_approval_only_while_ships_wait_to_dock() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	assert_false(hyperion.deck.launch_needs_approval(), "nobody waiting to dock")
	var waiting := _fighter()
	hyperion.deck.request_dock(waiting)
	assert_true(hyperion.deck.launch_needs_approval())
	var pilot := hyperion.spawn_crew(Character.pilot_data("Launcher", aircrew.faction_id, 0, galaxy.ids.next_pilot(), 30))
	assert_eq(ShipLaunch.launch_player(hyperion, 30, galaxy.ids), "")
	hyperion.deck.update(5)
	assert_eq(hyperion.deck.launches_waiting(), 1, "held for the controller")
	assert_eq(hyperion.deck.approve_launch(pilot.pilot_id), "")
	assert_eq(hyperion.deck.launches_waiting(), 0, "launched")


func test_the_view_shows_bays_and_queues() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	var fighter := _fighter()
	hyperion.deck.request_dock(fighter)
	var view := hyperion.deck.view()
	assert_eq(view.lanes.size(), 3)
	assert_eq(view.lanes[0].state, "free")
	assert_eq(view.lanes[0].name, "Bay 1", "as players read it")
	assert_eq(view.docks.size(), 1)
	assert_eq(view.docks[0].id, fighter.ship_id)
	assert_true(view.manual)


func test_the_hud_lists_waiting_ships_with_their_buttons() -> void:
	var hud: DeckControlHud = preload("res://ui/hud/deck_control_hud.tscn").instantiate()
	add_child_autofree(hud)
	hud.show_view({"manual": true, "lanes": [{"name": "Bay1", "state": "free"}],
			"docks": [{"id": 7, "name": "Alpha 7"}], "launches": [{"id": 3, "name": "Pilot"}],
			"launch_approval": true})
	var row := hud.get_node("Row7")
	assert_not_null(row.get_node("approve_dock"))
	assert_not_null(row.get_node("deny_dock"))
	assert_not_null(hud.get_node("Row3/approve_launch"))
	var asked := []
	hud.action_requested.connect(func(action: String, id: int) -> void: asked.append([action, id]))
	(row.get_node("deny_dock") as Button).pressed.emit()
	assert_eq(asked, [["deny_dock", 7]])


func test_only_the_seated_controllers_commands_count() -> void:
	var hyperion := _hyperion()
	var controller := _controller(hyperion)
	var cap := (hyperion.get_node("Consoles/DeckControl") as Console).get_capability(DeckControlCapability) \
			as DeckControlCapability
	var fighter := _fighter()
	hyperion.deck.request_dock(fighter)
	assert_eq(cap.apply("approve_dock", fighter.ship_id), "")
	assert_eq(cap.apply("approve_dock", 9999), "not waiting", "ids only pick from the queue")
	assert_eq(cap.apply("launch_everyone", 0), "no such action")
	assert_true(controller in (cap.get_parent() as Console).occupants)


func test_a_denied_launch_is_not_asked_again_at_once() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	hyperion.deck.request_dock(_fighter())  # Launches need approval now.
	var npc := hyperion.spawn_crew(Character.pilot_data("Npc", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_true(hyperion.deck.queue_launch(npc))
	hyperion.deck.deny_launch(npc.pilot_id)
	assert_false(hyperion.deck.queue_launch(npc), "refused for a while")


# What a waiting pilot is told (playtest 2026-12-27) ------------------------------

## The Hyperion with a near fighter cleared for each of its bays.
func _full_hyperion() -> Ship:
	var hyperion := _hyperion()
	for i in 3:
		assert_not_null(hyperion.deck.request_dock(_fighter()))
	return hyperion


## A fighter flown by a player on this machine (peer 1), so what they are told arrives here.
func _player_fighter(at := Vector3(0, 0, 3000)) -> Ship:
	var fighter := _fighter(at, 1)
	fighter.get_crew()[0]._player_pilot_id = 5
	return fighter


func test_a_waiting_ship_hears_how_many_go_before_it() -> void:
	var hyperion := _full_hyperion()
	var deck := hyperion.deck
	var far := _fighter(Vector3(0, 0, 25000))
	var near := _fighter()
	var last := _fighter()
	for f: Ship in [far, near, last]:
		deck.request_dock(f)
	assert_eq(deck.status_of(near), {"state": "waiting", "carrier": hyperion.ship_id, "ahead": 3},
			"the three docking now; the far one asked first, but goes after it")
	assert_eq(deck.status_of(last).ahead, 4)
	assert_eq(deck.status_of(far).ahead, 5, "both near ones go before it")
	far.place(Transform3D(Basis(), Vector3(0, 0, 3000)))
	assert_eq(deck.status_of(far).ahead, 3, "near now, and first in the queue")
	assert_eq(deck.status_of(near).ahead, 4)


func test_a_waiting_pilot_is_told_when_fewer_are_ahead() -> void:
	var hyperion := _full_hyperion()
	var first := _fighter()
	var player := _player_fighter()
	hyperion.deck.request_dock(first)
	hyperion.deck.request_dock(player)
	hyperion.deck.update(5)
	assert_eq(player.comms.dock_status.get("ahead"), 4)
	hyperion.deck.release(first)
	hyperion.deck.update(10)
	assert_eq(player.comms.dock_status.get("ahead"), 3)


func test_the_next_ship_waits_only_for_the_bay_to_rest() -> void:
	var hyperion := _hyperion()
	for bay in hyperion.deck.lanes():
		hyperion.deck.mark_used(bay)
	var fighter := _fighter()
	hyperion.deck.request_dock(fighter)
	assert_eq(hyperion.deck.status_of(fighter).get("ahead"), 0)


func test_with_a_controller_the_queue_goes_in_its_order() -> void:
	var hyperion := _hyperion()
	_controller(hyperion)
	var far := _fighter(Vector3(0, 0, 25000))
	var near := _fighter()
	hyperion.deck.request_dock(far)
	hyperion.deck.request_dock(near)
	assert_eq(hyperion.deck.status_of(near).get("ahead"), 1)
	assert_eq(hyperion.deck.status_of(far).get("ahead"), 0)


# A far ship's clearance goes to a near one (playtest 2026-12-27) ------------------

func test_a_near_ship_takes_the_bay_a_far_one_holds() -> void:
	# NPCs at the gate were cleared at once and held the bay for 2 minutes, while a player waited.
	var hyperion := _hyperion()
	var deck := hyperion.deck
	for i in 2:
		deck.request_dock(_fighter())
	var far := _player_fighter(Vector3(0, 0, 25000))
	var lane := deck.request_dock(far)
	assert_not_null(lane, "nobody nearer waits")
	deck.update(5)
	var other := _fighter(Vector3(0, 0, 30000))
	assert_null(deck.request_dock(other), "as far: it waits")
	var near := _fighter()
	assert_eq(deck.request_dock(near), lane)
	assert_null(deck.cleared_lane(far))
	assert_eq(deck.place_in_queue(far), 1, "at the front")
	deck.update(10)
	assert_eq(far.comms.dock_status.get("state"), "waiting", "its pilot is told")
	assert_eq(far.comms.dock_status.get("ahead"), 3)
	far.place(Transform3D(Basis(), Vector3(0, 0, 9000)))
	deck.release(near)
	deck.update(15)
	assert_eq(deck.cleared_lane(far), lane, "next, once near")


func test_the_farthest_ship_gives_up_its_bay() -> void:
	var hyperion := _hyperion()
	var deck := hyperion.deck
	var far := _fighter(Vector3(0, 0, 20000))
	var farthest := _fighter(Vector3(0, 0, 40000))
	for f: Ship in [far, farthest, _fighter()]:
		assert_not_null(deck.request_dock(f))
	assert_not_null(deck.request_dock(_fighter()))
	assert_null(deck.cleared_lane(farthest))
	assert_not_null(deck.cleared_lane(far))


func test_a_ship_that_came_near_keeps_its_bay() -> void:
	# Drifting over the edge of the range must not pass the bay to and fro.
	var hyperion := _hyperion()
	var deck := hyperion.deck
	var fighters: Array[Ship] = [_fighter(Vector3(0, 0, 25000)), _fighter(), _fighter()]
	for f in fighters:
		deck.request_dock(f)
	fighters[0].place(Transform3D(Basis(), Vector3(0, 0, 9900)))
	assert_null(deck.request_dock(_fighter()), "it is near now")
	deck.update(5)
	for f in fighters:
		f.place(Transform3D(Basis(), Vector3(0, 0, 10100)))
	deck.update(10)
	for f in fighters:
		assert_not_null(deck.cleared_lane(f))


func test_no_bay_is_taken_back_that_the_near_ship_could_not_use() -> void:
	var hyperion := _hyperion()
	var deck := hyperion.deck
	for i in 2:
		deck.request_dock(_fighter())
	var far := _fighter(Vector3(0, 0, 25000))
	var lane := deck.request_dock(far)
	deck.mark_used(lane)
	assert_null(deck.request_dock(_fighter()))
	assert_eq(deck.cleared_lane(far), lane)


func test_a_controllers_clearances_stand() -> void:
	var hyperion := _hyperion()
	var deck := hyperion.deck
	_controller(hyperion)
	var held: Array[Ship] = []
	for i in 3:
		held.append(_fighter(Vector3(0, 0, 25000)))
		deck.request_dock(held[i])
		assert_eq(deck.approve_dock(held[i].ship_id), "")
	assert_null(deck.request_dock(_fighter()))
	deck.update(5)
	for f in held:
		assert_not_null(deck.cleared_lane(f))
