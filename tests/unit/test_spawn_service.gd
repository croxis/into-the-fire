extends GutTest
## SpawnService: where a world's players come in (first spawn, rejoin) and
## where crews go when their ship is destroyed (RespawnRules). Server rules;
## clients only ask (request_spawn, request_spawn_points). Offline, this
## machine is the server.

var galaxy: Galaxy
var system: System
var aircrew: Faction
var b5: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction, x := 0.0) -> Ship:
	var ship: Ship = Content.instantiate(id)
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	ship.position = Vector3(x, 0, 0)
	return ship


func _crew_of(ship: Ship) -> Array:
	return ship.get_crew().filter(func(c: Character) -> bool: return not c.is_queued_for_deletion())


func test_spawn_points_list_each_system_with_any() -> void:
	_ship(&"b5:hyperion", b5).has_spawn_points = true
	var points: Dictionary = galaxy.spawns.spawn_points(aircrew)
	assert_eq(points.keys(), ["epsilon"])


func test_no_system_named_means_the_first_with_spawn_points() -> void:
	# A test player (--faction) doesn't know the scenario's system names.
	var points := {"sol": ["Hyperion"], "epsilon": ["Babylon 5"]}
	assert_eq(SpawnService.resolve_spawn_point(points, "", ""), ["sol", "Hyperion"])
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", ""), ["epsilon", "Babylon 5"])
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", "Babylon 5"), ["epsilon", "Babylon 5"])
	assert_eq(SpawnService.resolve_spawn_point({}, "", ""), [], "nowhere to spawn")
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", "Hyperion"), [], "not offered there")


func test_a_spawn_point_named_without_a_system_is_found_in_any_system() -> void:
	# --spawn-at names a ship but no system: look in every system, not the first.
	var points := {"epsilon": ["Babylon 5"], "sol": ["Hyperion", "Io Station"]}
	assert_eq(SpawnService.resolve_spawn_point(points, "", "Io Station"), ["sol", "Io Station"])
	assert_eq(SpawnService.resolve_spawn_point(points, "", "Nowhere"), [], "offered nowhere")


func test_a_spawn_point_name_in_two_systems_takes_the_first_system() -> void:
	# Points are in Zones order (spawn_points), the scenario's order: stable.
	var points := {"epsilon": ["Shuttle"], "sol": ["Shuttle"]}
	assert_eq(SpawnService.resolve_spawn_point(points, "", "Shuttle"), ["epsilon", "Shuttle"])


func test_a_destroyed_ships_crew_respawn_on_the_nearest_carrier() -> void:
	var carrier := _ship(&"b5:hyperion", b5, 1000)
	carrier.is_capital = true
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var before := _crew_of(carrier).size()
	fighter.spawn_crew(Character.pilot_data("Alpha 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	fighter.destroy()
	assert_eq(_crew_of(carrier).size(), before + 1, "the pilot is aboard the carrier again")


func test_with_no_respawn_the_crew_stay_dead() -> void:
	galaxy.spawns.rules = RespawnRules.new()
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	var carrier := _ship(&"b5:hyperion", b5, 1000)
	carrier.is_capital = true
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var before := _crew_of(carrier).size()
	fighter.spawn_crew(Character.pilot_data("Alpha 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	fighter.destroy()
	assert_eq(_crew_of(carrier).size(), before)


# Carrier air groups (slice 1b, owner 2026-12-15): wings count living pilots,
# and a player who spawns aboard a carrier with an air group joins a wing.

func _carrier_with_wings() -> Ship:
	var carrier := _ship(&"b5:hyperion", b5, 1000)
	carrier.is_capital = true
	carrier.has_spawn_points = true
	carrier.ship_id = galaxy.ids.next_ship()
	return carrier


func _fighter_pilot(fighter: Ship) -> Character:
	return fighter.spawn_crew(Character.pilot_data("Alpha 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))


func test_a_pilot_who_dies_with_their_ship_leaves_their_wing() -> void:
	galaxy.spawns.rules = RespawnRules.new()
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	var carrier := _carrier_with_wings()
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot_id)
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)
	assert_eq(galaxy.state.air_groups.wings(carrier.ship_id), PackedStringArray(["Zeta Wing"]),
			"the wing itself stays")


func test_a_pilot_with_no_carrier_to_respawn_aboard_leaves_their_wing() -> void:
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(99, "Zeta Wing", pilot_id)  # Their carrier is in another system.
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)


func test_a_pilot_who_respawns_keeps_their_wing() -> void:
	# Same pilot ID aboard the carrier (Character.serialize); the owner: the
	# wing is theirs wherever they respawn.
	var carrier := _carrier_with_wings()
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(77, "Zeta Wing", pilot_id)  # Not this carrier's.
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 77)
	assert_eq(galaxy.zones.character_by_pilot_id(pilot_id).current_ship, carrier)


func _spawn_player(player_name: String) -> Character:
	b5.accept_players = true
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	galaxy.spawns._request_spawn(b5.faction_id, "", "", "")  # Offline: from this machine, the server.
	return galaxy.zones.player_character(players.get_node(player_name).player_id)


func test_a_player_spawning_aboard_a_carrier_joins_its_smallest_wing() -> void:
	var carrier := _carrier_with_wings()
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", 1001)
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", 1002)
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", 1003)
	var player := _spawn_player("Ivanova")
	assert_not_null(player, "spawned")
	assert_eq(galaxy.state.air_groups.carrier_of(player.pilot_id), carrier.ship_id)
	assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Zeta Wing")
	assert_eq(player.wing_carrier_id, carrier.ship_id, "on their character, for clients (arena HUD)")
	assert_eq(player.wing, "Zeta Wing")


func test_a_player_spawning_aboard_a_ship_with_no_air_group_joins_none() -> void:
	var carrier := _carrier_with_wings()
	var player := _spawn_player("Ivanova")
	assert_not_null(player, "spawned")
	assert_eq(galaxy.state.air_groups.carrier_of(player.pilot_id), 0)
	assert_eq(galaxy.state.air_groups.wings(carrier.ship_id), PackedStringArray(), "no wing is made")


func test_a_pilot_whose_carrier_is_full_leaves_their_wing() -> void:
	var carrier := _carrier_with_wings()
	carrier.get_node("Crew").max_crew = carrier.get_node("Crew").get_child_count()  # No room aboard.
	var fighter := _ship(&"b5:aurora_starfury", aircrew)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot_id)
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)


# A destroyed carrier's wings, and off-duty pilots (owner, 2026-12-15).

func test_a_destroyed_carriers_wings_move_to_the_nearest_carrier_on_its_side() -> void:
	var lost := _carrier_with_wings()
	var near := _carrier_with_wings()
	near.position = Vector3(5000, 0, 0)
	var far := _carrier_with_wings()
	far.position = Vector3(50000, 0, 0)
	var narn := galaxy.factions.create("Narn Regime")
	var enemy := _ship(&"b5:hyperion", narn, 1500)  # Nearer, but not on its side.
	enemy.is_capital = true
	enemy.ship_id = galaxy.ids.next_ship()
	var fighter := _ship(&"b5:aurora_starfury", aircrew, 900)
	var flying := _fighter_pilot(fighter).pilot_id  # Out in a fighter: survives.
	var groups: AirGroups = galaxy.state.air_groups
	groups.add(lost.ship_id, "Alpha Wing", flying)
	groups.add(lost.ship_id, "Delta Wing", 1005)
	groups.remove(1005)  # Delta Wing's last pilot died.
	lost.destroy()
	assert_eq(groups.wings(lost.ship_id), PackedStringArray())
	assert_eq(groups.carrier_of(flying), near.ship_id)
	assert_eq(groups.wings(near.ship_id), PackedStringArray(["Alpha Wing"]), "the empty wing is dropped")
	assert_eq(groups.wings(enemy.ship_id), PackedStringArray())
	var pilot := galaxy.zones.character_by_pilot_id(flying)
	assert_eq(pilot.wing_carrier_id, near.ship_id, "their character follows (arena HUD)")
	assert_eq(pilot.wing, "Alpha Wing")


func test_a_destroyed_carriers_crew_who_respawn_keep_their_wing() -> void:
	var lost := _carrier_with_wings()
	var near := _carrier_with_wings()
	near.position = Vector3(5000, 0, 0)
	var aboard := lost.spawn_crew(Character.pilot_data("Alpha 1", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(lost.ship_id, "Alpha Wing", aboard.pilot_id)
	var pilot_id := aboard.pilot_id
	lost.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), near.ship_id)
	assert_true(near.get_crew().any(func(c: Character) -> bool: return c.pilot_id == pilot_id),
			"aboard the carrier their wing moved to")


func test_a_destroyed_carriers_wings_stay_when_no_carrier_is_left() -> void:
	var lost := _carrier_with_wings()
	var fighter := _ship(&"b5:aurora_starfury", aircrew, 900)
	var flying := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(lost.ship_id, "Alpha Wing", flying)
	lost.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(flying), lost.ship_id, "kept until a later rule")


func test_a_disconnected_player_is_off_duty_until_they_rejoin() -> void:
	_carrier_with_wings()
	var player := _spawn_player("Ivanova")
	assert_true(player.on_duty)
	player.pilot_disconnected()
	assert_false(player.on_duty)
	assert_false(player.serialize().get("on_duty", true), "it goes with them (launch, respawn)")
	player.pilot_rejoined(multiplayer.get_unique_id())
	assert_true(player.on_duty)


func test_a_disconnected_player_gives_up_their_objectives() -> void:
	var carrier := _carrier_with_wings()
	var player := _spawn_player("Ivanova")
	var board := galaxy.state.objectives
	var patrol := board.post(Objective.Type.PATROL, 0, b5.faction_id, 2, {"anchor_ship_id": carrier.ship_id}, "Patrol")
	assert_eq(board.claim(patrol.id, player.pilot_id, player.faction, galaxy.factions), "")
	player.pilot_disconnected()
	assert_eq(board.claimed_by(player.pilot_id), [] as Array[Objective])


func test_off_duty_pilots_are_not_counted_when_a_player_joins_a_wing() -> void:
	var carrier := _carrier_with_wings()
	var away := carrier.spawn_crew(Character.pilot_data("Away", b5.faction_id, 0, galaxy.ids.next_pilot()))
	away.on_duty = false
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", away.pilot_id)
	galaxy.state.air_groups.add(carrier.ship_id, "Beta Wing", 1001)
	var player := _spawn_player("Ivanova")
	assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Alpha Wing", "Away is off duty")
