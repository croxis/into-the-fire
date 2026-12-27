extends GutTest
## Priority target (the captain names it; every crew aboard sees it): only a
## seated commander may name one, only a ship the side knows, 0 clears it, and
## crew see it only for a ship they know (PriorityIndicator.named_ship).

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var ship: Ship
var enemy: Ship

const CREWMAN := 0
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
	for c in ship.get_node("Consoles").get_children():
		c.free()
	enemy = Content.instantiate(&"b5:aurora_starfury")
	enemy.ship_id = galaxy.ids.next_ship()
	system.add_ship(enemy)
	enemy.faction_id = narn.faction_id
	enemy.place(Transform3D(Basis(), Vector3(0, 0, -2000)))
	ship.detected_ships = [enemy]


func _command_console(rank_name := "Command") -> Console:
	var console := Console.new()
	console.name = rank_name
	console.min_rank = COMMANDER
	console.seats = 1
	console.add_child(CommandCapability.new())
	ship.get_node("Consoles").add_child(console)
	return console


func _player(player_name: String, rank: int) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return ship.spawn_crew(Character.pilot_data(player_name, ea.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), player.player_id, rank))


func test_a_seated_commander_names_a_detected_ship() -> void:
	_command_console()
	var captain := _player("Ann", COMMANDER)
	ship.crew.request_console(NodePath("Consoles/Command"))
	assert_eq(captain.current_console.name, &"Command")
	ship.crew.request_priority(enemy.ship_id)
	assert_eq(ship.priority_target_id, enemy.ship_id)
	ship.crew.request_priority(0)
	assert_eq(ship.priority_target_id, 0, "0 clears it")


func test_crew_who_cannot_command_are_refused() -> void:
	_command_console()
	var crewman := _player("Ben", CREWMAN)
	ship.crew.request_console(NodePath("Consoles/Command"))
	assert_null(crewman.current_console, "rank too low to sit there")
	ship.crew.request_priority(enemy.ship_id)
	assert_eq(ship.priority_target_id, 0, "not seated at the Command console")


func test_an_undetected_ship_or_the_ship_itself_is_refused() -> void:
	_command_console()
	_player("Ann", COMMANDER)  # The only player: requests come from its peer.
	ship.crew.request_console(NodePath("Consoles/Command"))
	ship.detected_ships = []
	ship.crew.request_priority(enemy.ship_id)
	assert_eq(ship.priority_target_id, 0, "a ship it doesn't detect")
	ship.detected_ships = [enemy]
	ship.crew.request_priority(ship.ship_id)
	assert_eq(ship.priority_target_id, 0, "not itself")


func test_any_ship_the_commanders_side_knows_may_be_named() -> void:
	# Playtest 2026-12-03: Babylon 5's own sensors missed its quiet patrol, which
	# the commander saw and selected through the side's picture (fog of war).
	_command_console()
	_player("Ann", COMMANDER)
	ship.crew.request_console(NodePath("Consoles/Command"))
	ship.detected_ships = []
	var wingmate: Ship = Content.instantiate(&"b5:aurora_starfury")
	wingmate.ship_id = galaxy.ids.next_ship()
	system.add_ship(wingmate)
	wingmate.faction_id = ea.faction_id
	wingmate.place(Transform3D(Basis(), Vector3(0, 0, 20000)))
	ship.crew.request_priority(wingmate.ship_id)
	assert_eq(ship.priority_target_id, wingmate.ship_id, "an own-side ship the ship's sensors miss")
	wingmate.detected_ships = [enemy]
	ship.crew.request_priority(enemy.ship_id)
	assert_eq(ship.priority_target_id, enemy.ship_id, "a ship another of the side detects")
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "proxima"
	galaxy.zones.add_system(elsewhere)
	var away: Ship = Content.instantiate(&"b5:aurora_starfury")
	away.ship_id = galaxy.ids.next_ship()
	elsewhere.add_ship(away)
	away.faction_id = ea.faction_id
	ship.crew.request_priority(away.ship_id)
	assert_eq(ship.priority_target_id, enemy.ship_id, "not a ship in another system")


func test_crew_see_the_priority_ship_only_when_they_know_it() -> void:
	ship.priority_target_id = enemy.ship_id
	assert_eq(PriorityIndicator.named_ship(ship), enemy)
	ship.priority_target_id = 999999
	assert_null(PriorityIndicator.named_ship(ship), "not a ship here")
	ship.priority_target_id = 0
	assert_null(PriorityIndicator.named_ship(ship))
	assert_null(PriorityIndicator.named_ship(null))
