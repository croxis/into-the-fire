extends GutTest
## The HUD's console list (ConsolePanel): what it shows for the player's ship,
## worked out as a client sees it (seats from characters, rank from the
## ladder). Structural: GUT's window blocks simulated clicks.

var galaxy: Galaxy
var ea: Faction
var ship: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander"])
	ea.rank_titles = PackedStringArray(["Crewman", "Ens", "Lt", "Lt Cmdr", "Cmdr"])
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


func _console(console_name: String, min_rank := 0, seats := 1) -> Console:
	var console := Console.new()
	console.name = console_name
	console.min_rank = min_rank
	console.seats = seats
	var helm := HelmCapability.new()
	helm.name = "Helm"
	console.add_child(helm)
	ship.get_node("Consoles").add_child(console)
	return console


func _crew(crew_name: String, rank: int, player := false) -> Character:
	var player_id := 0
	if player:
		var players: Players = galaxy.get_node("Players")
		players.check_player(crew_name, "pw", multiplayer.get_unique_id())
		player_id = (players.get_node(crew_name) as Player).player_id
	return ship.spawn_crew(Character.pilot_data(crew_name, ea.faction_id,
			multiplayer.get_unique_id() if player else 0, galaxy.ids.next_pilot(), player_id, rank))


func _entry(rows: Array[Dictionary], console_name: String) -> Dictionary:
	for r in rows:
		if r.name == console_name:
			return r
	return {}


func test_each_console_shows_who_sits_there_and_whether_i_may() -> void:
	var helm := _console("Helm")
	_console("Command", 4)
	var npc := _crew("Helmsman", 2)
	helm.take(npc)
	var me := _crew("Ann", 0, true)
	var rows := ConsolePanel.entries(ship, me)
	assert_eq(rows.size(), 2)
	var h := _entry(rows, "Helm")
	assert_eq(h.occupants, ["Lt Helmsman"])
	assert_eq(h.why, "", "I may take it from the NPC")
	assert_eq(h.capabilities, "Helm")
	assert_eq(_entry(rows, "Command").why, "needs rank Commander")


func test_my_own_console_offers_leave() -> void:
	var helm := _console("Helm")
	var me := _crew("Ann", 0, true)
	helm.take(me)
	var h := _entry(ConsolePanel.entries(ship, me), "Helm")
	assert_true(h.mine)
	assert_eq(h.path, NodePath("Consoles/Helm"))


func test_a_console_full_of_players_is_full() -> void:
	var helm := _console("Helm")
	helm.take(_crew("Bob", 0, true))
	var me := _crew("Ann", 0, true)
	assert_eq(_entry(ConsolePanel.entries(ship, me), "Helm").why, "full")


func test_shown_aboard_capitals_and_multi_seat_craft_only() -> void:
	ship.is_capital = false  # The Hyperion is one by its scene: a small craft here.
	assert_false(ConsolePanel.shows_for(ship), "no consoles")
	var cockpit := _console("Cockpit")
	assert_false(ConsolePanel.shows_for(ship), "one console, one seat: nothing to switch")
	ship.is_capital = true
	assert_true(ConsolePanel.shows_for(ship))
	ship.is_capital = false
	cockpit.seats = 0
	assert_true(ConsolePanel.shows_for(ship), "a ready room")


func test_the_panel_builds_its_rows() -> void:
	ship.is_capital = true
	_console("Helm")
	var me := _crew("Ann", 0, true)
	var panel := ConsolePanel.new()
	add_child_autofree(panel)
	panel.refresh(me)
	assert_true(panel.visible)
	assert_eq(panel.get_child_count(), 2, "a title and one row")
	panel.refresh(null)
	assert_false(panel.visible, "no character, no list")


func test_the_hud_layer_has_the_console_list() -> void:
	var layer := HudLayer.new()
	autofree(layer)
	assert_not_null(layer.find_child("ConsolePanel", true, false))
