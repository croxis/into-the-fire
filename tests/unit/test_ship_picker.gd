extends GutTest
## Hangars slice 3 (#46): a player in a carrier's ready room sees the stored
## ships they may take (HangarCapability's picker), picks one and launches in
## it. The server checks the pick when it is asked and again when a queued
## launch goes (AccessRules), whatever ID a client sends; the list goes only
## to the player seated there. NPC pilots pick by the same rules.

const STARFURY := &"b5:aurora_starfury"

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction
var raiders: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Commander"])
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	raiders = galaxy.factions.create("Raiders", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)

## A Hyperion with no hangar, whatever its scene has: these tests give it their
## own, or test a carrier without one.
func _hyperion() -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	for node in carrier.find_children("*", "", true, false):
		if node is ShipStorage:
			node.get_parent().remove_child(node)
			node.free()
	return carrier


## A Hyperion (it has a ready room) with a Starfury hangar holding
## [param count] stored Starfuries of its side, numbered.
func _carrier(count := 3) -> Ship:
	var carrier: Ship = _hyperion()
	carrier.ship_id = galaxy.ids.next_ship()
	var hangar := ShipStorage.new()
	hangar.name = &"Hangar"
	hangar.capacity = 6
	hangar.accepts = [STARFURY]
	hangar.stock_id = STARFURY
	hangar.stock_count = count
	carrier.add_child(hangar)
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	ShipStorage.number_stored([carrier] as Array[SpaceObject], galaxy.ids)
	return carrier


func _hangar(carrier: Ship) -> ShipStorage:
	return carrier.get_component(ShipStorage) as ShipStorage


func _room(carrier: Ship) -> HangarCapability:
	return carrier.ready_room().get_capability(HangarCapability) as HangarCapability


## A player logged in on this machine's peer, aboard [param carrier] in its ready room.
func _player(carrier: Ship, player_name := "Ann", faction := aircrew, rank := 0) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return carrier.spawn_crew(Character.pilot_data(player_name, faction.faction_id,
			multiplayer.get_unique_id(), galaxy.ids.next_pilot(), player.player_id, rank))


func _player_id(player_name := "Ann") -> int:
	return ((galaxy.get_node("Players") as Players).get_node(player_name) as Player).player_id


func _stored_ids(carrier: Ship) -> Array[int]:
	var out: Array[int] = []
	for r in _hangar(carrier).stored():
		out.append(r.object_id)
	return out


func _launched() -> Ship:
	for ship in system.get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			return ship
	return null


func _ids_of(rows: Array) -> Array[int]:
	var out: Array[int] = []
	for row: Dictionary in rows:
		out.append(int(row.id))
	return out


func test_a_player_picks_a_ship_and_launches_that_one() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	var picked := _stored_ids(carrier)[2]  # Not the oldest.
	_room(carrier).request_launch_ship(picked)
	var fighter := _launched()
	assert_not_null(fighter, "launched")
	assert_eq(fighter.ship_id, picked, "the ship picked")
	assert_eq(me.pilot_id, galaxy.zones.player_character(_player_id()).pilot_id)
	assert_false(picked in _stored_ids(carrier), "out of the hangar")
	assert_eq(fighter.ownership.owner_faction_id, ea.faction_id, "its carrier's side's")
	assert_eq(fighter.ownership.home_id, carrier.ship_id, "based where it flew from")


func test_the_list_shows_only_the_ships_the_player_may_take() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	var ids := _stored_ids(carrier)
	var hurt: ObjectRecord = _hangar(carrier).stored()[0]
	hurt.health = ObjectRecord.Hull.new()
	hurt.health.hull = 50
	var taken: ObjectRecord = _hangar(carrier).stored()[1]
	taken.ownership = ShipOwnership.for_faction(ea.faction_id)
	taken.ownership.assigned_pilot_id = me.pilot_id + 100  # Someone else's.
	var rows: Variant = _room(carrier).ships_for_peer(multiplayer.get_unique_id())
	assert_eq(_ids_of(rows), [ids[0], ids[2]] as Array[int])
	var first: Dictionary = rows[0]
	assert_eq(first.content_id, String(STARFURY), "its type")
	var full := int(Content.registry.scene_property(STARFURY, &"max_health", 100))
	assert_almost_eq(float(first.condition), 50.0 / full, 0.001, "its condition")
	assert_eq(float(rows[1].condition), 1.0)


func test_nobody_outside_the_ready_room_gets_the_list() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	carrier.ready_room().vacate(me)
	assert_null(_room(carrier).ships_for_peer(multiplayer.get_unique_id()), "not seated there: nothing sent")
	assert_null(_room(carrier).ships_for_peer(12345), "a peer not logged in: nothing")


func test_a_ship_the_player_may_not_take_is_refused_even_by_id() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	var kept: ObjectRecord = _hangar(carrier).stored()[1]
	kept.ownership = ShipOwnership.for_pilot(me.pilot_id + 100)  # Someone's private ship.
	var before := _stored_ids(carrier)
	assert_eq(ShipLaunch.launch_player(carrier, _player_id(), galaxy.ids, kept.object_id), "not yours")
	assert_eq(ShipLaunch.launch_player(carrier, _player_id(), galaxy.ids, 987654), "no such ship aboard")
	_room(carrier).request_launch_ship(kept.object_id)  # The RPC's way.
	assert_null(_launched(), "nothing launched")
	assert_eq(_stored_ids(carrier), before, "every ship still kept")
	assert_true(me in carrier.get_crew(), "still aboard")


func test_another_side_may_not_take_a_faction_ship() -> void:
	var carrier := _carrier(1)
	_player(carrier, "Raider", raiders)
	assert_eq(ShipLaunch.launch_player(carrier, _player_id("Raider"), galaxy.ids, _stored_ids(carrier)[0]),
			"not yours")
	assert_eq(ShipLaunch.launch_player(carrier, _player_id("Raider"), galaxy.ids),
			"no ship you may take (not yours)", "nor any, by asking for the first")


func test_a_queued_launch_remembers_the_pick_and_checks_it_again() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	var picked := _stored_ids(carrier)[1]
	assert_true(carrier.deck.queue_launch(me, picked))
	assert_eq(carrier.deck.launch_craft(me), picked)
	# Before it goes, the ship is assigned to someone else.
	var record: ObjectRecord = _hangar(carrier).stored()[1]
	record.ownership = ShipOwnership.for_faction(ea.faction_id)
	record.ownership.assigned_pilot_id = me.pilot_id + 100
	carrier.deck.update(1)
	assert_null(_launched(), "refused as it goes")
	assert_eq(carrier.deck.launches_waiting(), 0, "out of the queue")
	assert_true(picked in _stored_ids(carrier))

	record.ownership.assigned_pilot_id = me.pilot_id  # Now hers.
	assert_true(carrier.deck.queue_launch(me, picked))
	carrier.deck.update(2)
	assert_not_null(_launched())
	assert_eq(_launched().ship_id, picked, "the ship picked when it queued")


func test_a_type_can_ask_for_rank() -> void:
	var carrier := _carrier(1)
	_player(carrier)
	assert_eq(ShipLaunch.min_rank_for(STARFURY), 0, "Starfuries: the lowest rank (unconfirmed, Q9)")
	var record: ObjectRecord = _hangar(carrier).stored()[0]
	var hangar := _hangar(carrier)
	var me := galaxy.zones.player_character(_player_id())
	assert_eq(AccessRules.refusal(me, hangar.ownership_of(record), 2), "needs rank Lieutenant")


func test_a_carrier_without_a_hangar_offers_a_new_ship() -> void:
	var carrier: Ship = _hyperion()
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	_player(carrier)
	var rows: Variant = _room(carrier).ships_for_peer(multiplayer.get_unique_id())
	assert_eq(_ids_of(rows), [0] as Array[int], "one: a new one")
	_room(carrier).request_launch_ship(0)
	assert_not_null(_launched())


func test_an_npc_pilot_takes_a_ship_it_may_and_skips_one_it_may_not() -> void:
	var carrier := _carrier(2)
	var npc := carrier.spawn_crew(Character.pilot_data("Zeta 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	var oldest: ObjectRecord = _hangar(carrier).stored()[0]
	oldest.ownership = ShipOwnership.for_faction(ea.faction_id)
	oldest.ownership.assigned_pilot_id = npc.pilot_id + 100
	var second := _stored_ids(carrier)[1]
	assert_eq(ShipLaunch.choose_craft(carrier, npc), second, "the oldest it may take")
	assert_eq(ShipLaunch.launch(carrier, npc, galaxy.ids, ShipLaunch.choose_craft(carrier, npc)), "")
	assert_eq(_launched().ship_id, second)


func test_the_ready_room_hud_lists_the_choices_and_launches_the_one_picked() -> void:
	var carrier := _carrier()
	_player(carrier)
	var hud: Control = preload("res://ui/capital/capital_ui.tscn").instantiate()
	hud.bind_console(carrier.ready_room())  # Before it is in the tree, as HudLayer.show_console does.
	add_child_autofree(hud)  # Asks for the list: the host answers itself.
	await wait_process_frames(1)  # The ask is deferred.
	var list := hud.find_child("Ships", true, false) as ItemList
	assert_eq(list.item_count, 3, "each stored ship")
	assert_string_contains(list.get_item_text(0), "Aurora Starfury")
	assert_string_contains(list.get_item_text(0), "100%")
	var picked := _stored_ids(carrier)[1]
	list.select(1)
	hud.request_launch.emit()
	assert_not_null(_launched())
	assert_eq(_launched().ship_id, picked, "the one picked on the HUD")


func test_a_refused_pick_is_told_to_the_player() -> void:
	var carrier := _carrier()
	_player(carrier)
	_room(carrier).request_launch_ship(987654)  # Gone: someone took it first.
	assert_eq(carrier.comms.reply, "Launch refused: that ship is no longer aboard. Pick another")


func test_each_refusal_says_why_in_words() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	var record: ObjectRecord = _hangar(carrier).stored()[0]
	record.ownership = ShipOwnership.for_faction(ea.faction_id)
	record.ownership.assigned_pilot_id = me.pilot_id + 100
	_room(carrier).request_launch_ship(record.object_id)
	assert_eq(carrier.comms.reply, "Launch refused: that ship is assigned to another pilot")
	carrier.ready_room().vacate(me)
	carrier.crew.request_launch()
	assert_eq(carrier.comms.reply, "Launch refused: you must be in the ready room")


func test_an_empty_hangar_says_so_in_the_ready_room() -> void:
	var carrier := _carrier(0)
	_player(carrier)
	_room(carrier).request_ships()
	assert_eq(_room(carrier).choices.size(), 0)
	assert_eq(_room(carrier).note, "There are no ships in the hangar")


func test_a_launch_that_waits_for_a_bay_says_so_until_it_goes() -> void:
	var carrier := _carrier()
	_player(carrier)
	carrier.get_node("Spawner").bays_closed = true  # As if each were taken.
	_room(carrier).request_launch_ship(0)
	assert_eq(carrier.comms.reply, "Waiting to launch: every launch bay is in use")
	_room(carrier).request_ships()
	assert_eq(_room(carrier).note, "Waiting to launch: every launch bay is in use", "and it stays in the ready room")
	assert_eq(_room(carrier).choices.size(), 3)


func test_deck_controls_no_is_told_and_so_is_asking_again() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	carrier.get_node("Spawner").bays_closed = true
	_room(carrier).request_launch_ship(0)
	carrier.deck.deny_launch(me.pilot_id)
	assert_eq(carrier.comms.reply, "Launch refused: deck control turned you down. You can ask again in 30 s")
	carrier.comms.reply = ""
	_room(carrier).request_launch_ship(0)
	assert_eq(carrier.comms.reply, "Launch refused: deck control turned you down. You can ask again in 30 s")
	assert_eq(carrier.deck.launches_waiting(), 0)


func test_losing_the_place_in_the_launch_queue_is_told() -> void:
	var carrier := _carrier()
	var me := _player(carrier)
	carrier.get_node("Spawner").bays_closed = true
	var picked := _stored_ids(carrier)[0]
	_room(carrier).request_launch_ship(picked)
	_hangar(carrier).take(_hangar(carrier).stored()[0])  # Someone else's now.
	carrier.deck.update(5)
	assert_eq(carrier.comms.reply, "Launch refused: that ship is no longer aboard. Pick another")
	assert_eq(carrier.deck.launch_wait(me), "")
