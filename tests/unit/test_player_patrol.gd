extends GutTest
## A patrol only players may take (owner, 2026-12-27: "there should always be a patrol
## mission that a player could join, npcs dont"): beside the commander's own posting,
## which NPCs fill within a second. Never full, kept whatever the commander wants out.

var galaxy: Galaxy
var system: System
var b5: Faction
var carrier: Ship
var board: ObjectiveBoard


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	b5 = galaxy.factions.create("Babylon 5")
	system = _system("epsilon")
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = b5.faction_id
	board = galaxy.state.objectives


func _system(title: String) -> System:
	var made: System = preload("res://systems/system_template.tscn").instantiate()
	made.name = title
	galaxy.zones.add_system(made)
	return made


func _posted() -> Objective:
	return CommanderPatrol.keep_player_patrol_posted(board, carrier, 20000.0)


func _npc(pilot_name := "Alpha 1") -> Character:
	var pilot := carrier.spawn_crew(Character.pilot_data(pilot_name, b5.faction_id, 0, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", pilot.pilot_id)
	galaxy.state.air_groups.tag(pilot)
	return pilot


## A logged-in player on peer [param peer] aboard the carrier, whose home station is
## [param home_id] (-1: the carrier; 0: none).
func _player(player_name: String, peer: int, home_id := -1) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", peer)
	# The spawner itself: spawn_crew would send camera RPCs to a peer that isn't there.
	var data := Character.pilot_data(player_name, b5.faction_id,
			peer, galaxy.ids.next_pilot(), players.find_player_by_netid(peer).player_id)
	data["wing_carrier_id"] = carrier.ship_id if home_id == -1 else home_id
	return carrier.get_node("CrewMultiplayerSpawner").spawn(data)


## Another ship of the same side in the same system.
func _other_ship() -> Ship:
	var other: Ship = Content.instantiate(&"b5:hyperion")
	other.ship_id = galaxy.ids.next_ship()
	system.add_ship(other)
	other.faction_id = b5.faction_id
	return other


func test_npcs_never_take_it() -> void:
	var patrol := _posted()
	var pilot := _npc()
	assert_false(CrewOrders.can_do(pilot, patrol))
	assert_false(CrewOrders.claim_posted(pilot, galaxy), "nothing else is posted")
	assert_eq(board.claim(patrol.id, pilot.pilot_id, b5, galaxy.factions, carrier.ship_id), "for players only",
			"the board itself refuses")
	assert_eq(patrol.claims, [] as Array[int])


func test_a_player_can_take_it_with_the_npc_patrol_full() -> void:
	var npc_patrol := CommanderPatrol.keep_patrol_posted(board, 99, carrier, 1, 20000.0)
	var patrol := _posted()
	assert_true(CrewOrders.claim_posted(_npc(), galaxy))
	assert_eq(npc_patrol.state, Objective.State.FILLED)
	var me := _player("Ivanova", 5)
	assert_eq(galaxy.replicator.relevant_for(me), [patrol] as Array[Objective], "still offered")
	assert_eq(galaxy.replicator.claim_for_peer(5, patrol.id), "")
	assert_eq(patrol.claims, [me.pilot_id] as Array[int])
	assert_eq(patrol.state, Objective.State.OPEN, "and still open to the next player")


# Owner, 2026-12-27: an Earthforce pilot at Babylon 5 was offered the Hyperion's patrol too.
func test_a_player_is_offered_only_their_home_stations_patrols() -> void:
	var other := _other_ship()
	var home := [_posted(), CommanderPatrol.keep_patrol_posted(board, 99, carrier, 2, 20000.0)]
	var away := [CommanderPatrol.keep_player_patrol_posted(board, other, 20000.0),
			CommanderPatrol.keep_patrol_posted(board, 98, other, 2, 20000.0)]
	var me := _player("Ivanova", 5)
	assert_eq(galaxy.replicator.relevant_for(me), home as Array[Objective], "both of its own, no other's")
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, me, galaxy.factions)  # A host's reads the server's whole board.
	for patrol: Objective in home:
		assert_not_null(panel.find_child("Accept%d" % patrol.id, true, false), str(patrol))
	for patrol: Objective in away:
		assert_null(panel.find_child("Accept%d" % patrol.id, true, false), str(patrol))
		assert_eq(galaxy.replicator.claim_for_peer(5, patrol.id), "only for pilots based there", "asked for anyway")
		assert_eq(patrol.claims, [] as Array[int])
	assert_eq(galaxy.replicator.claim_for_peer(5, home[1].id), "", "their home's NPC patrol, while it has room")


func test_home_is_the_wing_they_joined_not_the_ship_they_are_aboard() -> void:
	var other := _other_ship()
	var here := _posted()
	var home := CommanderPatrol.keep_player_patrol_posted(board, other, 20000.0)
	var me := _player("Ivanova", 5, other.ship_id)
	assert_eq(me.current_ship, carrier)
	assert_eq(galaxy.replicator.relevant_for(me), [home] as Array[Objective])
	assert_ne(galaxy.replicator.claim_for_peer(5, here.id), "")


func test_a_player_with_no_home_is_offered_no_patrol() -> void:
	var patrol := _posted()
	var anchorless := board.post(Objective.Type.PATROL, 0, b5.faction_id, 1, {}, "Patrol nowhere")
	var me := _player("Ivanova", 5, 0)
	assert_eq(galaxy.replicator.relevant_for(me), [] as Array[Objective])
	for o: Objective in [patrol, anchorless]:
		assert_ne(galaxy.replicator.claim_for_peer(5, o.id), "")


func test_other_postings_are_offered_wherever_home_is() -> void:
	var other := _other_ship()
	var me := _player("Ivanova", 5)
	for type: Objective.Type in [Objective.Type.INTERCEPT, Objective.Type.REINFORCE,
			Objective.Type.HYPERSPACE_PATROL]:
		var o := board.post(type, 0, b5.faction_id, 1, {"anchor_ship_id": other.ship_id}, "Theirs")
		assert_has(galaxy.replicator.relevant_for(me), o, str(o))
		assert_eq(galaxy.replicator.claim_for_peer(5, o.id), "", str(o))
		board.cancel(o.id)


func test_a_patrol_they_hold_still_shows_when_their_home_changes() -> void:
	var patrol := _posted()
	var me := _player("Ivanova", 5)
	assert_eq(galaxy.replicator.claim_for_peer(5, patrol.id), "")
	me.wing_carrier_id = 0  # Their wing moved to another carrier, or they left it.
	assert_eq(galaxy.replicator.relevant_for(me), [patrol] as Array[Objective])


func test_npcs_claim_another_ships_patrol_as_before() -> void:
	var patrol := CommanderPatrol.keep_patrol_posted(board, 98, _other_ship(), 2, 20000.0)
	var pilot := _npc()
	assert_has(board.open_for(b5, galaxy.factions, pilot.wing_carrier_id), patrol)
	assert_eq(board.claim(patrol.id, pilot.pilot_id, b5, galaxy.factions, pilot.wing_carrier_id), "")


func test_it_has_room_for_every_player() -> void:
	assert_gt(CommanderPatrol.PLAYER_SLOTS, preload("res://network/network.gd").MAX_PEERS + 1,
			"clients and the host, with one to spare")


func test_the_commander_keeps_the_two_apart() -> void:
	var patrol := _posted()
	assert_null(CommanderPatrol.posting_of(board, 0, carrier), "not taken for the NPCs'")
	var npc_patrol := CommanderPatrol.keep_patrol_posted(board, 0, carrier, 3, 20000.0)
	assert_ne(npc_patrol, patrol)
	var me := _player("Ivanova", 5)
	galaxy.replicator.claim_for_peer(5, patrol.id)
	CommanderPatrol.keep_patrol_posted(board, 0, carrier, 0, 20000.0)
	assert_true(npc_patrol.is_closed(), "stood down")
	assert_eq(_posted(), patrol, "the players' stays, one of it")
	assert_eq(patrol.claims, [me.pilot_id] as Array[int])
	assert_eq(board.assigned_to(me.pilot_id), [] as Array[Objective], "nobody is recalled from it")


func test_a_dead_players_place_opens_again() -> void:
	var patrol := _posted()
	assert_eq(board.claim(patrol.id, 4242, b5, galaxy.factions, carrier.ship_id, true), "")
	_posted()
	assert_eq(patrol.claims, [] as Array[int], "no such pilot in the world")


func test_it_follows_a_carrier_to_another_system() -> void:
	var patrol := _posted()
	system.get_node("ships").remove_child(carrier)
	_system("narn").add_ship(carrier)
	var after := _posted()
	assert_true(patrol.is_closed())
	assert_eq(after.params.system, "narn")


func test_it_goes_when_its_carrier_is_destroyed() -> void:
	var patrol := _posted()
	galaxy.spawns.on_ship_destroyed(carrier)
	assert_true(patrol.is_closed(), "nothing left to patrol round")


func test_its_open_places_hold_back_no_reinforcements() -> void:
	_posted()
	_npc("Alpha 1")
	_npc("Alpha 2")
	assert_eq(CommanderReinforce.spare_pilots(board, carrier).size(), 2, "no NPC is wanted for it")


func test_a_client_and_a_save_know_it_is_for_players() -> void:
	var patrol := _posted()
	assert_true(Objective.from_data(patrol.to_data()).is_for_players())
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 1), OK)
	var loaded := WorldSave.load_from(store)
	store.close()
	var kept := loaded.objectives.filter(func(o: Objective) -> bool: return o.id == patrol.id)
	assert_eq(kept.size(), 1)
	assert_true((kept[0] as Objective).is_for_players(), "still theirs after a restart")


func test_the_hud_offers_it() -> void:
	var patrol := _posted()
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, _player("Ivanova", 5), galaxy.factions)
	assert_not_null(panel.find_child("Accept%d" % patrol.id, true, false))
