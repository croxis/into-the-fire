extends GutTest
## NPCs give players the first chance at a posted mission (owner's playtest, 2026-12-27,
## #90: "NPCs should wait 30s before taking a mission"): NPCs filled every patrol
## about a second after it was posted. Urgent orders don't wait, nor does anything no
## player could take.

## The server tick the missions are posted on.
const POSTED := 1000

var galaxy: Galaxy
var system: System
var b5: Faction
var carrier: Ship
var board: ObjectiveBoard
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = POSTED
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	b5 = galaxy.factions.create("Babylon 5")
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.intercept_range = 20000.0
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = b5.faction_id
	board = galaxy.state.objectives


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _npc() -> Character:
	var pilot := carrier.spawn_crew(Character.pilot_data("Alpha 1", b5.faction_id, 0, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", pilot.pilot_id)
	galaxy.state.air_groups.tag(pilot)
	return pilot


## A logged-in player aboard the carrier, whose home station is [param home_id]
## (-1: the carrier).
func _player(home_id := -1) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ivanova", "pw", 5)
	# The spawner itself: spawn_crew would send camera RPCs to a peer that isn't there.
	var data := Character.pilot_data("Ivanova", b5.faction_id,
			5, galaxy.ids.next_pilot(), players.find_player_by_netid(5).player_id)
	data["wing_carrier_id"] = carrier.ship_id if home_id == -1 else home_id
	return carrier.get_node("CrewMultiplayerSpawner").spawn(data)


func _patrol() -> Objective:
	return CommanderPatrol.keep_patrol_posted(board, 99, carrier, 2, 20000.0)


## Moves the game's clock to [param seconds] after the posting.
func _after(seconds: float) -> void:
	NetworkTime._tick = POSTED + roundi(seconds * NetworkTime.tickrate)


func test_an_npc_leaves_a_new_mission_to_players_for_30_seconds() -> void:
	_player()
	var patrol := _patrol()
	var pilot := _npc()
	assert_false(CrewOrders.claim_posted(pilot, galaxy), "just posted")
	_after(29.9)
	assert_false(CrewOrders.claim_posted(pilot, galaxy), "not yet")
	_after(30.0)
	assert_true(CrewOrders.claim_posted(pilot, galaxy))
	assert_has(patrol.claims, pilot.pilot_id)


func test_urgent_orders_are_taken_at_once() -> void:
	_player()
	var params := {"position": Vector3(1000, 0, 0), "contact_ship_id": 77,
			"anchor_ship_id": carrier.ship_id, "system": "epsilon"}
	for type: Objective.Type in [Objective.Type.INTERCEPT, Objective.Type.ESCORT]:
		var urgent := board.post(type, 99, b5.faction_id, 1, params, "Urgent")
		var pilot := _npc()
		assert_true(CrewOrders.claim_posted(pilot, galaxy), urgent.description)
		assert_has(urgent.claims, pilot.pilot_id)


func test_no_wait_with_no_player_in_the_world() -> void:
	_patrol()
	assert_true(CrewOrders.claim_posted(_npc(), galaxy))


func test_no_wait_for_a_patrol_away_from_the_players_home() -> void:
	_player(0)  # No home station: offered no patrol.
	_patrol()
	assert_true(CrewOrders.claim_posted(_npc(), galaxy))


func test_no_wait_while_the_player_holds_a_mission() -> void:
	var me := _player()
	var held := CommanderPatrol.keep_player_patrol_posted(board, carrier, 20000.0)
	assert_eq(board.claim(held.id, me.pilot_id, b5, galaxy.factions, carrier.ship_id, true), "")
	_patrol()
	assert_true(CrewOrders.claim_posted(_npc(), galaxy), "one claim at a time")


func test_no_wait_while_the_player_is_away() -> void:
	var me := _player()
	me.player_connected = false
	_patrol()
	assert_true(CrewOrders.claim_posted(_npc(), galaxy))


## Owner, 0.4.0: a patrol flashed up and an NPC had it again. The wait was
## counted from the posting alone, which a standing patrol is long past.
func test_a_reopened_slot_is_left_to_players_again() -> void:
	_player()
	var patrol := _patrol()
	_after(30.0)
	var first := _npc()
	assert_true(CrewOrders.claim_posted(first, galaxy))
	assert_true(CrewOrders.claim_posted(_npc(), galaxy), "both slots taken")
	_after(100.0)
	board.release(patrol.id, first.pilot_id)
	var next := _npc()
	assert_false(CrewOrders.claim_posted(next, galaxy), "just reopened")
	_after(129.9)
	assert_false(CrewOrders.claim_posted(next, galaxy), "not yet")
	_after(130.0)
	assert_true(CrewOrders.claim_posted(next, galaxy))


func test_an_added_slot_is_left_to_players_too() -> void:
	_player()
	var patrol := _patrol()
	_after(100.0)
	board.set_slots(patrol.id, 3)
	var pilot := _npc()
	assert_false(CrewOrders.claim_posted(pilot, galaxy), "just added")
	_after(130.0)
	assert_true(CrewOrders.claim_posted(pilot, galaxy))


func test_taking_a_slot_away_does_not_restart_the_wait() -> void:
	_player()
	var patrol := _patrol()
	_after(100.0)
	board.set_slots(patrol.id, 1)
	assert_true(CrewOrders.claim_posted(_npc(), galaxy))
