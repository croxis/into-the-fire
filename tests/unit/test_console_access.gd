extends GutTest
## Consoles slice 1: seats, rank access, a player taking a console from an NPC,
## leaving, and the server-checked requests a client sends. An enlisted gunner
## can't take the commander's console; the commander may man a turret.

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var ship: Ship

const CREWMAN := 0
const LIEUTENANT := 2
const COMMANDER := 4


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander"])
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	# A blank test ship: the Hyperion's own consoles (bridge, helm, ready room) are
	# tested in test_capital_consoles and test_ready_room.
	for c in ship.get_node("Consoles").get_children():
		c.free()


## A console on the ship: [param seats] seats, [param min_rank], one capability.
func _console(console_name: String, min_rank := CREWMAN, seats := 1) -> Console:
	var console := Console.new()
	console.name = console_name
	console.min_rank = min_rank
	console.seats = seats
	var capability := ConsoleCapability.new()
	capability.name = "Capability"
	console.add_child(capability)
	ship.get_node("Consoles").add_child(console)
	return console


func _npc(npc_name: String, rank: int, faction: Faction = null) -> Character:
	var f := faction if faction else ea
	return ship.spawn_crew(Character.pilot_data(npc_name, f.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))


## A player logged in from this machine's peer, aboard the ship.
func _player(player_name: String, rank: int) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return ship.spawn_crew(Character.pilot_data(player_name, ea.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), player.player_id, rank))


# Rank and side ----------------------------------------------------------------

func test_an_enlisted_gunner_cannot_take_the_commanders_console() -> void:
	var command := _console("Command", COMMANDER)
	var gunner := _npc("Gunner", CREWMAN)
	assert_eq(command.refusal(gunner), "needs rank Commander")
	assert_ne(command.take(gunner), "")
	assert_null(gunner.current_console)


func test_in_a_play_test_system_players_may_use_any_console() -> void:
	var command := _console("Command", COMMANDER)
	var me := _player("Ann", CREWMAN)
	assert_eq(command.refusal(me), "needs rank Commander", "not in an ordinary system")
	(System.find_for(ship) as System).players_use_any_console = true
	assert_eq(command.take(me), "", "test_system: a crewman takes the commander's console")
	assert_eq(command.refusal(_npc("Gunner", CREWMAN)), "needs rank Commander", "NPCs still need the rank")


func test_the_test_system_lets_players_use_any_console() -> void:
	var test_system: System = Content.instantiate(&"b5:test_system")
	autofree(test_system)
	assert_true(test_system.players_use_any_console)


func test_the_commander_may_man_a_turret() -> void:
	var turret := _console("AftTurret", CREWMAN)
	var captain := _npc("Captain", COMMANDER)
	assert_eq(turret.take(captain), "")
	assert_eq(captain.current_console, turret)


func test_only_crew_aboard_and_on_the_ships_side() -> void:
	var helm := _console("Helm")
	assert_eq(helm.refusal(_npc("G'Kar", COMMANDER, narn)), "not this ship's side")
	var elsewhere: Ship = Content.instantiate(&"b5:hyperion")
	elsewhere.ship_id = galaxy.ids.next_ship()
	system.add_ship(elsewhere)
	elsewhere.faction_id = ea.faction_id
	var visitor := elsewhere.spawn_crew(Character.pilot_data("Visitor", ea.faction_id, 0,
			galaxy.ids.next_pilot(), 0, COMMANDER))
	assert_eq(helm.refusal(visitor), "not aboard")


# Seats and takeover -------------------------------------------------------------

func test_a_one_seat_console_holds_one() -> void:
	var helm := _console("Helm")
	assert_eq(helm.take(_npc("A", CREWMAN)), "")
	var second := _npc("B", CREWMAN)
	assert_eq(helm.take(second), "full", "an NPC never displaces")
	assert_null(second.current_console)


func test_a_ready_room_seats_any_number() -> void:
	var ready_room := _console("ReadyRoom", CREWMAN, 0)
	for i in 12:
		assert_eq(ready_room.take(_npc("Pilot %d" % i, CREWMAN)), "")
	assert_eq(ready_room.occupants.size(), 12)
	assert_false(ready_room.is_full())


func test_one_leaving_the_ship_leaves_the_others_seated() -> void:
	var ready_room := _console("ReadyRoom", CREWMAN, 0)
	var a := _npc("A", CREWMAN)
	var b := _npc("B", CREWMAN)
	ready_room.take(a)
	ready_room.take(b)
	ship.get_node("Crew").remove_passenger(a)
	autofree(a)
	assert_eq(ready_room.occupants, [b] as Array[Character])
	assert_eq(b.current_console, ready_room)


func test_a_player_with_the_rank_takes_a_console_from_an_npc() -> void:
	var helm := _console("Helm", LIEUTENANT)
	var npc := _npc("Helmsman", LIEUTENANT)
	helm.take(npc)
	var me := _player("Ann", LIEUTENANT)
	assert_eq(helm.take(me), "")
	assert_eq(helm.occupant, me)
	assert_null(npc.current_console, "the NPC steps aside")


func test_a_player_never_displaces_a_player() -> void:
	var helm := _console("Helm")
	var first := _player("Ann", COMMANDER)
	helm.take(first)
	var second := _player("Bob", COMMANDER)
	assert_eq(helm.take(second), "full")
	assert_eq(helm.occupant, first)


func test_taking_a_console_leaves_the_last_one() -> void:
	var a := _console("Helm")
	var b := _console("Sensors")
	var npc := _npc("Crew", CREWMAN)
	a.take(npc)
	assert_eq(b.take(npc), "")
	assert_eq(a.occupants, [], "one seat at a time")
	assert_eq(npc.current_console, b)


func test_a_character_can_sit_again_after_leaving() -> void:
	# vacate() used to free the brain's BTPlayer, so a second seat broke.
	var a := _console("Helm")
	var b := _console("Sensors")
	var npc := _npc("Crew", CREWMAN)
	a.take(npc)
	a.vacate(npc)
	assert_eq(npc.current_console, null)
	assert_eq(b.take(npc), "")
	var bt_player: BTPlayer = npc.get_node("BrainHSM/OperatingConsoleState").bt_player
	assert_true(is_instance_valid(bt_player) and bt_player.active, "its console trees run again")


# Requests from clients ----------------------------------------------------------

func test_a_player_asks_for_a_console_and_to_leave_it() -> void:
	var helm := _console("Helm")
	var me := _player("Ann", CREWMAN)
	ship.request_console(NodePath("Consoles/Helm"))
	assert_eq(me.current_console, helm)
	ship.request_leave_console()
	assert_null(me.current_console)


func test_a_request_is_checked_on_the_server() -> void:
	_console("Command", COMMANDER)
	var me := _player("Ann", CREWMAN)
	ship.request_console(NodePath("Consoles/Command"))
	assert_null(me.current_console, "rank too low")
	ship.request_console(NodePath("Crew"))
	ship.request_console(NodePath("/root"))
	ship.request_console(NodePath("Consoles/Nothing"))
	ship.request_console(NodePath("Consoles/../Crew"))
	assert_null(me.current_console, "only this ship's consoles, by relative path")


func test_no_reaching_another_ships_console_or_leaving_from_elsewhere() -> void:
	var other: Ship = Content.instantiate(&"b5:hyperion")
	other.ship_id = galaxy.ids.next_ship()
	system.add_ship(other)
	other.faction_id = ea.faction_id
	var far_console := Console.new()
	far_console.name = "Helm"
	far_console.add_child(ConsoleCapability.new())
	other.get_node("Consoles").add_child(far_console)
	var me := _player("Ann", COMMANDER)
	ship.request_console(ship.get_path_to(far_console))
	assert_null(me.current_console, "not this ship's console")
	other.request_console(NodePath("Consoles/Helm"))
	assert_null(me.current_console, "asked of a ship it isn't aboard")
	_console("Helm").take(me)
	other.request_leave_console()
	assert_not_null(me.current_console, "leaving is asked of its own ship")


func test_a_wing_with_its_own_ladder_is_measured_by_rank_name() -> void:
	var wing := galaxy.factions.create("Zeta Wing", true, true, false, ea)
	wing.ranks = PackedStringArray(["Pilot", "Lieutenant", "Commander"])  # Its own ladder.
	var helm := _console("Helm", LIEUTENANT)  # Index 2 on the ship's (EA) ladder.
	var lt := _npc("Wing Lt", 1, wing)  # "Lieutenant" on the wing's ladder.
	assert_eq(helm.refusal(lt), "", "a Lieutenant either way")
	var pilot := _npc("Wing Pilot", 0, wing)  # "Pilot": not on the ship's ladder at all.
	assert_eq(helm.refusal(pilot), "needs rank Lieutenant")


func test_a_freed_occupant_no_longer_holds_its_seat() -> void:
	var helm := _console("Helm")
	var gone := _npc("Gone", CREWMAN)
	helm.take(gone)
	gone.free()
	assert_false(helm.is_full())
	assert_eq(helm.take(_npc("Next", CREWMAN)), "")
