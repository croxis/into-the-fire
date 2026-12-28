extends GutTest
## Economy slice 7a (#35; owner 2026-12-22): each faction ship has one captain,
## who sets who of its side may use its consoles: anyone in the faction (the
## default, as before), members of a rank or higher, or the crew list only. A
## ship with no captain, or whose captain died or left the side, gets the
## highest-ranked member aboard. The ready room stays open; NPC crew are the
## ship's own and are never locked out.

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var ship: Ship
var bridge: Console
var helm: Console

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
	for c in ship.get_node("Consoles").get_children():
		if c.get_capability(HangarCapability) == null:
			c.free()  # Keep only the ready room.
	bridge = _console("Bridge")
	helm = _console("Helm")


func _console(console_name: String, min_rank := CREWMAN) -> Console:
	var console := Console.new()
	console.name = console_name
	console.min_rank = min_rank
	var capability := ConsoleCapability.new()
	capability.name = "Capability"
	console.add_child(capability)
	ship.get_node("Consoles").add_child(console)
	return console


func _npc(npc_name: String, rank: int, faction: Faction = null) -> Character:
	var f := faction if faction else ea
	return ship.spawn_crew(Character.pilot_data(npc_name, f.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))


## A player logged in from this machine's peer, aboard the ship.
func _player(player_name: String, rank: int, faction: Faction = null) -> Character:
	var f := faction if faction else ea
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node(player_name)
	return ship.spawn_crew(Character.pilot_data(player_name, f.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), player.player_id, rank))


func _ready_room() -> Console:
	return ship.ready_room()


# Who is captain ---------------------------------------------------------------

func test_with_no_captain_the_highest_rank_aboard_becomes_captain() -> void:
	_npc("Crewman", CREWMAN)
	var lieutenant := _npc("Lieutenant", LIEUTENANT)
	_npc("Visitor", COMMANDER, narn)
	assert_eq(ShipCaptain.captain_of(ship), lieutenant, "the top rank of the ship's side, not a visitor")
	assert_eq(ship.ownership.captain_pilot_id, lieutenant.pilot_id, "kept on the ship's ownership")


func test_a_captain_stays_captain_when_a_higher_rank_comes_aboard() -> void:
	var lieutenant := _npc("Lieutenant", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), lieutenant)
	_npc("Commander", COMMANDER)
	assert_eq(ShipCaptain.captain_of(ship), lieutenant, "until replaced")


func test_a_captain_who_died_is_replaced_by_the_top_rank_aboard() -> void:
	var commander := _npc("Commander", COMMANDER)
	var lieutenant := _npc("Lieutenant", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), commander)
	commander.free()
	assert_eq(ShipCaptain.captain_of(ship), lieutenant)


func test_a_captain_who_left_the_side_is_replaced() -> void:
	var commander := _npc("Commander", COMMANDER)
	var lieutenant := _npc("Lieutenant", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), commander)
	narn.add_member(commander)
	assert_eq(ShipCaptain.captain_of(ship), lieutenant)


func test_a_captain_away_from_the_ship_stays_captain() -> void:
	var other: Ship = Content.instantiate(&"b5:hyperion")
	other.ship_id = galaxy.ids.next_ship()
	system.add_ship(other)
	other.faction_id = ea.faction_id
	var commander := other.spawn_crew(Character.pilot_data("Commander", ea.faction_id, 0,
			galaxy.ids.next_pilot(), 0, COMMANDER))
	ship.ownership = ShipOwnership.for_faction(ea.faction_id)
	ship.ownership.captain_pilot_id = commander.pilot_id
	_npc("Lieutenant", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), commander, "alive and on the side: still captain")


func test_nobody_aboard_no_captain() -> void:
	assert_null(ShipCaptain.captain_of(ship))
	assert_true(ship.ownership == null or ship.ownership.captain_pilot_id == 0)


# Access -----------------------------------------------------------------------

func test_by_default_anyone_of_the_side_may_use_consoles() -> void:
	_npc("Commander", COMMANDER)
	var me := _player("Ann", CREWMAN)
	assert_eq(helm.refusal(me), "", "as before: anyone in the faction")


func test_crew_list_only_refuses_players_not_on_it() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", LIEUTENANT)
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.CREW_LIST, 0), "")
	assert_eq(helm.refusal(other), "not on the crew list")
	assert_eq(helm.refusal(captain), "", "the captain always may")
	assert_eq(ShipCaptain.set_crew(ship, captain, other.pilot_id, true), "")
	assert_eq(helm.refusal(other), "", "on the crew list")
	assert_eq(ShipCaptain.set_crew(ship, captain, other.pilot_id, false), "")
	assert_eq(helm.refusal(other), "not on the crew list", "taken off again")


func test_a_player_on_the_crew_list_stays_on_it_in_their_next_life() -> void:
	# Owner 2026-12-22: kept by player ID, which outlives each character.
	var captain := _player("Ann", COMMANDER)
	var bob := _player("Bob", LIEUTENANT)
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.CREW_LIST, 0), "")
	assert_eq(ShipCaptain.set_crew(ship, captain, bob.pilot_id, true), "")
	assert_eq(Array(ship.ownership.allowed_players), [bob.get_player_id()])
	var player_id := bob.get_player_id()
	bob.free()  # Bob dies...
	var again := ship.spawn_crew(Character.pilot_data("Bob", ea.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), player_id, LIEUTENANT))  # ...and comes back aboard.
	assert_eq(helm.refusal(again), "", "still on the crew list")
	var view := ShipCaptain.view(ship)
	assert_eq(view.crew, [{"pilot_id": again.pilot_id, "player_id": player_id, "name": "Bob"}])
	ship.ownership = null  # As a client has it before a view.
	ShipCaptain.apply_view(ship, view)
	assert_eq(helm.refusal(again), "", "a client shown the view agrees")
	ShipCaptain.apply_view(ship, ShipCaptain.view(ship))
	assert_eq(ShipCaptain.set_crew(ship, captain, player_id, false, true), "", "off by player ID")
	assert_eq(Array(ship.ownership.allowed_players), [])


func test_npc_crew_are_never_locked_out() -> void:
	var captain := _player("Ann", COMMANDER)
	var gunner := _npc("Gunner", CREWMAN)
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.CREW_LIST, 0), "")
	assert_eq(helm.refusal(gunner), "", "the ship's own NPC crew")


func test_rank_access_needs_the_rank() -> void:
	var captain := _player("Ann", COMMANDER)
	var crewman := _player("Bob", CREWMAN)
	var lieutenant := _player("Cid", LIEUTENANT)
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.RANK, LIEUTENANT), "")
	assert_eq(helm.refusal(crewman), "captain allows Lieutenant or higher")
	assert_eq(helm.refusal(lieutenant), "")
	assert_eq(ShipCaptain.set_crew(ship, captain, crewman.pilot_id, true), "")
	assert_eq(helm.refusal(crewman), "", "the crew list lets them in at any rank")


func test_console_ranks_still_apply_to_those_allowed() -> void:
	var captain := _player("Ann", COMMANDER)
	var crewman := _player("Bob", CREWMAN)
	var command := _console("Command", COMMANDER)
	assert_eq(ShipCaptain.set_crew(ship, captain, crewman.pilot_id, true), "")
	assert_eq(command.refusal(crewman), "needs rank Commander", "the takeover rules still settle by rank")


func test_the_ready_room_stays_open() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", CREWMAN)
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.CREW_LIST, 0), "")
	assert_eq(_ready_room().refusal(other), "", "anyone may wait to launch")


# Who may change it ------------------------------------------------------------

func test_only_the_captain_sets_access() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), captain)
	assert_eq(ShipCaptain.set_access(ship, other, ShipOwnership.Access.CREW_LIST, 0), "not the captain")
	assert_eq(ship.ownership.access, ShipOwnership.Access.FACTION, "unchanged")
	assert_eq(ShipCaptain.set_crew(ship, other, other.pilot_id, true), "not the captain")
	assert_false(other.get_player_id() in ship.ownership.allowed_players)


func test_bad_settings_are_refused() -> void:
	var captain := _player("Ann", COMMANDER)
	assert_eq(ShipCaptain.set_access(ship, captain, 7, 0), "no such access")
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.RANK, 9), "no such rank")
	assert_eq(ShipCaptain.set_access(ship, captain, ShipOwnership.Access.RANK, -1), "no such rank")


func test_the_crew_list_takes_only_the_side_aboard() -> void:
	var captain := _player("Ann", COMMANDER)
	var visitor := _npc("G'Kar", CREWMAN, narn)
	assert_eq(ShipCaptain.set_crew(ship, captain, visitor.pilot_id, true), "not of this ship's side")
	assert_eq(ShipCaptain.set_crew(ship, captain, 99999, true), "not aboard")
	assert_eq(ShipCaptain.set_crew(ship, captain, 99999, false), "", "anyone may be taken off")


func test_the_captain_hands_over_to_someone_aboard() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", CREWMAN)
	assert_eq(ShipCaptain.set_captain(ship, other, other.pilot_id), "not the captain or the faction's leader")
	assert_eq(ShipCaptain.set_captain(ship, captain, other.pilot_id), "")
	assert_eq(ShipCaptain.captain_of(ship), other)
	var visitor := _npc("G'Kar", CREWMAN, narn)
	assert_eq(ShipCaptain.set_captain(ship, other, visitor.pilot_id), "not of this ship's side")


func test_the_faction_leader_names_a_captain() -> void:
	var captain := _npc("Commander", COMMANDER)
	var leader := _player("Ann", CREWMAN)
	var other := _npc("Lieutenant", LIEUTENANT)
	assert_eq(ShipCaptain.captain_of(ship), captain)
	ea.leader_id = leader.pilot_id
	assert_eq(ShipCaptain.set_captain(ship, leader, other.pilot_id), "")
	assert_eq(ShipCaptain.captain_of(ship), other)


# What clients see ---------------------------------------------------------------

func test_the_view_carries_the_captain_and_access() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", CREWMAN)
	ShipCaptain.set_access(ship, captain, ShipOwnership.Access.RANK, LIEUTENANT)
	ShipCaptain.set_crew(ship, captain, other.pilot_id, true)
	var view := ShipCaptain.view(ship)
	assert_eq(view.captain_pilot_id, captain.pilot_id)
	assert_eq(view.captain_name, "Ann")
	assert_eq(view.access, ShipOwnership.Access.RANK)
	assert_eq(view.min_rank, LIEUTENANT)
	assert_eq(view.crew, [{"pilot_id": other.pilot_id, "player_id": other.get_player_id(), "name": "Bob"}])
	assert_eq(view.leaders, [])


func test_only_a_leader_is_told_that_they_lead() -> void:
	var leader := _player("Ann", CREWMAN)
	var other := _player("Bob", CREWMAN)
	ea.leader_player_id = leader.get_player_id()
	assert_eq(ShipCaptain.view(ship, leader).leaders, [leader.pilot_id])
	assert_eq(ShipCaptain.view(ship, other).leaders, [], "nor who does")
	assert_eq(ShipCaptain.set_captain(ship, leader, other.pilot_id), "", "a player leader names one too")


func test_a_client_shown_the_view_greys_consoles_as_the_server_refuses() -> void:
	var captain := _player("Ann", COMMANDER)
	var other := _player("Bob", CREWMAN)
	ShipCaptain.set_access(ship, captain, ShipOwnership.Access.CREW_LIST, 0)
	var view := ShipCaptain.view(ship)
	ship.ownership = null  # As a client has it before a view.
	ShipCaptain.apply_view(ship, view)
	assert_eq(helm.refusal(other), "not on the crew list")
	assert_eq(helm.refusal(captain), "")


# Requests from clients ----------------------------------------------------------

func test_requests_come_from_the_senders_own_character() -> void:
	var captain := _player("Ann", COMMANDER)
	ShipCaptain.captain_of(ship)
	ship.crew.request_set_access(ShipOwnership.Access.CREW_LIST, 0)
	assert_eq(ship.ownership.access, ShipOwnership.Access.CREW_LIST, "the host's own player, the captain")
	var bob := _npc("Bob", CREWMAN)
	ship.crew.request_crew_list(bob.pilot_id, true)
	assert_true(bob.pilot_id in ship.ownership.allowed)
	ship.crew.request_make_captain(bob.pilot_id)
	assert_eq(ship.ownership.captain_pilot_id, bob.pilot_id)
	ship.crew.request_set_access(ShipOwnership.Access.FACTION, 0)
	assert_eq(ship.ownership.access, ShipOwnership.Access.CREW_LIST, "Ann is no longer captain")
	assert_eq(captain.current_ship, ship)


func test_fighters_have_no_captain() -> void:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = ea.faction_id
	var pilot := fighter.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, galaxy.ids.next_pilot(), 0,
			COMMANDER))
	assert_null(ShipCaptain.captain_of(fighter), "flown, not crewed")
	assert_eq(ShipCaptain.set_crew(fighter, pilot, pilot.pilot_id, true), "not the captain",
			"so nobody puts themselves on its launch list")
	assert_null(fighter.ownership)
