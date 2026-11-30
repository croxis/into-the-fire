extends GutTest
## NPC crew taking consoles (CrewConsoles): free seats by priority, the lowest
## qualifying rank first; a commander's order overrides; a displaced NPC moves
## on; a console a player leaves is taken again. Crew with other objectives (a
## pilot waiting to launch) are left alone.

var galaxy: Galaxy
var ea: Faction
var ship: Ship
var board: ObjectiveBoard

const CREWMAN := 0
const LIEUTENANT := 2
const COMMANDER := 4


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander"])
	var system: System = preload("res://systems/system_template.tscn").instantiate()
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
	board = galaxy.state.objectives


func _console(console_name: String, priority: int, min_rank := CREWMAN, seats := 1) -> Console:
	var console := Console.new()
	console.name = console_name
	console.priority = priority
	console.min_rank = min_rank
	console.seats = seats
	console.add_child(ConsoleCapability.new())
	ship.get_node("Consoles").add_child(console)
	return console


func _npc(npc_name: String, rank: int) -> Character:
	return ship.spawn_crew(Character.pilot_data(npc_name, ea.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))


func _player(player_name: String, rank: int) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return ship.spawn_crew(Character.pilot_data(player_name, ea.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), player.player_id, rank))


func test_free_seats_fill_by_priority() -> void:
	var sensors := _console("Sensors", 1)
	var helm := _console("Helm", 5)
	var crew := _npc("Crew", CREWMAN)
	CrewConsoles.fill(ship, board)
	assert_eq(crew.current_console, helm, "the helm first")
	assert_eq(sensors.occupants, [])


func test_the_lowest_qualifying_rank_goes_first() -> void:
	var command := _console("Command", 9, COMMANDER)
	var helm := _console("Helm", 5)
	var captain := _npc("Captain", COMMANDER)
	var crewman := _npc("Crewman", CREWMAN)
	CrewConsoles.fill(ship, board)
	assert_eq(captain.current_console, command, "only the commander may take it")
	assert_eq(crewman.current_console, helm, "the helm goes to the crewman, not the captain")


func test_crew_with_other_orders_are_left_alone() -> void:
	_console("Helm", 5)
	var pilot := _npc("Zeta 1", LIEUTENANT)
	CommanderPatrol.keep_patrol_posted(board, 99, ship, 1, 20000.0)
	board.claim(board.issued_by(99)[0].id, pilot.pilot_id, ea, galaxy.factions)
	CrewConsoles.fill(ship, board)
	assert_null(pilot.current_console, "waiting to launch on patrol")


func test_a_console_a_player_leaves_is_taken_again() -> void:
	var helm := _console("Helm", 5)
	var npc := _npc("Helmsman", CREWMAN)
	CrewConsoles.fill(ship, board)
	var me := _player("Ann", CREWMAN)
	assert_eq(helm.take(me), "")
	assert_null(npc.current_console, "it stepped aside")
	helm.vacate(me)
	CrewConsoles.fill(ship, board)
	assert_eq(npc.current_console, helm, "back at the helm")


func test_a_displaced_npc_moves_to_the_next_console() -> void:
	var helm := _console("Helm", 5)
	var sensors := _console("Sensors", 1)
	var npc := _npc("Helmsman", CREWMAN)
	CrewConsoles.fill(ship, board)
	helm.take(_player("Ann", CREWMAN))
	CrewConsoles.fill(ship, board)
	assert_eq(npc.current_console, sensors)


func test_a_commanders_order_overrides_priority() -> void:
	var helm := _console("Helm", 5)
	var sensors := _console("Sensors", 1)
	var a := _npc("A", CREWMAN)
	var b := _npc("B", CREWMAN)
	CrewConsoles.fill(ship, board)  # One at the helm, one at sensors.
	var at_sensors := a if a.current_console == sensors else b
	var at_helm := b if at_sensors == a else a
	CrewConsoles.order_to(board, 99, at_sensors, helm)
	CrewConsoles.fill(ship, board)
	assert_eq(at_sensors.current_console, helm, "ordered there")
	assert_eq(at_helm.current_console, sensors, "the one moved aside took the free console")


func test_an_order_never_displaces_a_player_and_waits() -> void:
	var helm := _console("Helm", 5)
	var me := _player("Ann", CREWMAN)
	helm.take(me)
	var npc := _npc("Helmsman", CREWMAN)
	CrewConsoles.order_to(board, 99, npc, helm)
	CrewConsoles.fill(ship, board)
	assert_eq(helm.occupant, me)
	assert_null(npc.current_console, "it waits for the order")
	helm.vacate(me)
	CrewConsoles.fill(ship, board)
	assert_eq(npc.current_console, helm)


func test_a_new_order_replaces_the_old() -> void:
	var helm := _console("Helm", 5)
	var sensors := _console("Sensors", 1)
	var npc := _npc("Crew", CREWMAN)
	CrewConsoles.order_to(board, 99, npc, helm)
	CrewConsoles.order_to(board, 99, npc, sensors)
	var orders := board.assigned_to(npc.pilot_id)
	assert_eq(orders.size(), 1)
	CrewConsoles.fill(ship, board)
	assert_eq(npc.current_console, sensors)


func test_an_npc_on_console_duty_takes_no_posting() -> void:
	var helm := _console("Helm", 5)
	var pilot := ship.spawn_crew(Character.pilot_data("Zeta 1", wing().faction_id, 0, galaxy.ids.next_pilot()))
	CrewConsoles.order_to(board, 99, pilot, helm)
	CommanderPatrol.keep_patrol_posted(board, 99, ship, 1, 20000.0)
	assert_null(CrewOrders.claim_best(pilot, galaxy), "on duty at the helm")


func test_players_get_no_console_orders_yet() -> void:
	var helm := _console("Helm", 5)
	assert_null(CrewConsoles.order_to(board, 99, _player("Ann", CREWMAN), helm))


## A wing under the ship's faction (wing pilots may patrol).
func wing() -> Faction:
	var w := galaxy.factions.find_by_name("Zeta Wing")
	return w if w else galaxy.factions.create("Zeta Wing", true, true, false, ea)


func test_the_system_fills_its_ships_consoles() -> void:
	var helm := _console("Helm", 5)
	var npc := _npc("Crew", CREWMAN)
	(System.find_for(ship) as System).fill_consoles()
	assert_eq(npc.current_console, helm)
