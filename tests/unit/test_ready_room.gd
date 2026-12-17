extends GutTest
## The ready room (consoles slice 1): the Launch button became a console with
## any number of seats. Players arriving aboard a carrier with one sit there
## (its HUD has Launch) and launch from it; NPC pilots may too. Babylon 5 and
## the Hyperion have one; Babylon 5's command console needs a Commander.

var galaxy: Galaxy
var ea: Faction
var aircrew: Faction
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Petty Officer", "Ensign", "Lieutenant",
			"Lieutenant Commander", "Commander", "Captain"])
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _carrier(id := &"b5:hyperion") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	return ship


func _player(carrier: Ship, player_name: String) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return carrier.spawn_crew(Character.pilot_data(player_name, aircrew.faction_id,
			multiplayer.get_unique_id(), galaxy.ids.next_pilot(), player.player_id))


func test_babylon_5_and_the_hyperion_have_ready_rooms() -> void:
	for id in [&"b5:babylon_5", &"b5:hyperion"]:
		var ship: Ship = Content.instantiate(id)
		autofree(ship)
		var room := ship.get_node_or_null("Consoles/ReadyRoom") as Console
		assert_not_null(room, "%s has one" % id)
		assert_eq(room.seats, 0, "any number")
		assert_false(room.npc_fill, "idle crew aren't put there")
		assert_not_null(room.get_capability(HangarCapability))


func test_babylon_5s_command_console_needs_a_commander() -> void:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	autofree(b5)
	var command := b5.get_node("Consoles/StationCommand") as Console
	assert_eq(ea.rank_name(command.min_rank), "Commander")
	assert_gt(command.priority, (b5.get_node("Consoles/ReadyRoom") as Console).priority)


func test_an_arriving_player_sits_in_the_ready_room() -> void:
	var carrier := _carrier()
	var me := _player(carrier, "Ann")
	assert_eq(me.current_console, carrier.ready_room())


func test_a_player_launches_from_the_ready_room_and_the_others_stay() -> void:
	var carrier := _carrier()
	var me := _player(carrier, "Ann")
	var other := _player(carrier, "Bob")
	assert_eq(ShipLaunch.launch(carrier, me, galaxy.ids), "")
	assert_eq(carrier.ready_room().occupants, [other] as Array[Character], "Bob is still waiting")
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	assert_not_null(fighter.get_node("Consoles/Cockpit").occupant, "Ann flies")


func test_an_npc_pilot_launches_from_the_ready_room() -> void:
	var carrier := _carrier()
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, 99, carrier, 1, 20000.0)
	var pilot := carrier.spawn_crew(Character.pilot_data("Zeta 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)  # Flies for this carrier.
	CrewConsoles.order_to(galaxy.state.objectives, 99, pilot, carrier.ready_room())
	CrewConsoles.fill(carrier, galaxy.state.objectives)
	assert_eq(pilot.current_console, carrier.ready_room(), "ordered to wait there")
	CrewOrders.claim_best(pilot, galaxy)
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")


func test_a_player_launches_only_from_the_ready_room() -> void:
	# The rule is the server's, not only the HUD's: request_launch checks it.
	var carrier := _carrier()
	var me := _player(carrier, "Ann")
	carrier.ready_room().vacate(me)
	var players: Players = galaxy.get_node("Players")
	var id: int = (players.get_node("Ann") as Player).player_id
	assert_eq(ShipLaunch.launch_player(carrier, id, galaxy.ids), "not in the ready room")
	carrier.ready_room().take(me)
	assert_eq(ShipLaunch.launch_player(carrier, id, galaxy.ids), "")


func test_the_hangar_launches_whoever_sits_there() -> void:
	var carrier := _carrier()
	var me := _player(carrier, "Ann")
	var hangar := carrier.ready_room().get_capability(HangarCapability) as HangarCapability
	assert_eq(hangar.launch(me, galaxy.ids), "")
	var stranger := carrier.spawn_crew(Character.pilot_data("Passenger", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_ne(hangar.launch(stranger, galaxy.ids), "", "not seated in the hangar")
