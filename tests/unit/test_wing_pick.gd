extends GutTest
## Picking a wing at join (carrier air groups slice 2, owner 2026-12-15): where
## the scenario says players pick (SpawnService.players_pick_wing: PvE, later
## PvP), the join picker lists each spawn ship's wings and the player picks
## one. The wing name comes from a client, so the server checks it is one of
## that carrier's wings and refuses the spawn otherwise. No wing named: the
## smallest, as in the Sandbox. Offline, this machine is the server.

var galaxy: Galaxy
var system: System
var b5: Faction
var carrier: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	b5 = galaxy.factions.create("Babylon 5", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "ran"
	galaxy.zones.add_system(system)
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.name = "Babylon 5"
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = b5.faction_id
	carrier.is_capital = true
	carrier.has_spawn_points = true
	var groups := galaxy.state.air_groups
	groups.add(carrier.ship_id, "Alpha Wing", 1001)
	groups.add(carrier.ship_id, "Alpha Wing", 1002)
	groups.add(carrier.ship_id, "Beta Wing", 1003)
	galaxy.spawns.players_pick_wing = true


## Spawns a player through the server's own request (offline, from this
## machine) asking for [param wing]; returns their character, or null.
func _spawn(player_name: String, wing: String) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	galaxy.spawns._request_spawn(b5.faction_id, "", "", wing)
	return galaxy.zones.player_character(players.get_node(player_name).player_id)


func test_a_player_joins_the_wing_they_picked() -> void:
	var player := _spawn("Ivanova", "Alpha Wing")
	assert_not_null(player, "spawned")
	if player:
		assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Alpha Wing", "not the smallest")
		assert_eq(galaxy.state.air_groups.carrier_of(player.pilot_id), carrier.ship_id)


func test_a_wing_the_carrier_doesnt_have_is_refused() -> void:
	assert_null(_spawn("Ivanova", "Psi Corps"), "no spawn")
	assert_null(_spawn("Garibaldi", "../Alpha Wing"), "nothing but its wings' names")


func test_no_wing_named_means_the_smallest() -> void:
	# A test player with no --wing, and the Sandbox.
	var player := _spawn("Ivanova", "")
	assert_not_null(player)
	if player:
		assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Beta Wing")


func test_where_players_dont_pick_a_named_wing_is_ignored() -> void:
	# The Sandbox: the server picks; a client's wing counts for nothing.
	galaxy.spawns.players_pick_wing = false
	var player := _spawn("Ivanova", "Alpha Wing")
	assert_not_null(player)
	if player:
		assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Beta Wing", "the smallest")


func test_check_wing() -> void:
	var groups := galaxy.state.air_groups
	assert_eq(SpawnService.check_wing(groups, carrier.ship_id, "Beta Wing"), "")
	assert_eq(SpawnService.check_wing(groups, carrier.ship_id, ""), "", "none: the server picks")
	assert_ne(SpawnService.check_wing(groups, carrier.ship_id, "Zeta Wing"), "", "not this carrier's")
	assert_ne(SpawnService.check_wing(groups, 999, "Alpha Wing"), "", "another carrier's")


func test_spawn_wings_lists_each_spawn_ships_wings_with_their_sizes() -> void:
	var points: Dictionary = galaxy.spawns.spawn_points(b5)
	assert_eq(galaxy.spawns.spawn_wings(points),
			{"ran": {"Babylon 5": {"Alpha Wing": 2, "Beta Wing": 1}}})


func test_no_wings_are_offered_where_players_dont_pick() -> void:
	galaxy.spawns.players_pick_wing = false
	assert_eq(galaxy.spawns.spawn_wings(galaxy.spawns.spawn_points(b5)), {})


func test_a_host_gets_the_wings_with_its_spawn_points() -> void:
	watch_signals(galaxy.spawns)
	galaxy.spawns.request_spawn_points("Babylon 5")
	assert_signal_emitted_with_parameters(galaxy.spawns, "spawn_points_received",
			["Babylon 5", {"ran": ["Babylon 5"]}, {"ran": {"Babylon 5": {"Alpha Wing": 2, "Beta Wing": 1}}},
			{"note": "", "advanced": {}}])
