extends GutTest
## SpawnService: where a world's players come in (first spawn, rejoin) and
## where crews go when their ship is destroyed (RespawnRules). Server rules;
## clients only ask (request_spawn, request_spawn_points). Offline, this
## machine is the server.

var galaxy: Galaxy
var system: System
var zeta: Faction
var b5: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, false, ea)
	zeta = galaxy.factions.create("Zeta Wing", true, true, false, b5)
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
	var points: Dictionary = galaxy.spawns.spawn_points(zeta)
	assert_eq(points.keys(), ["epsilon"])


func test_no_system_named_means_the_first_with_spawn_points() -> void:
	# A test player (--faction) doesn't know the scenario's system names.
	var points := {"sol": ["Hyperion"], "epsilon": ["Babylon 5"]}
	assert_eq(SpawnService.resolve_spawn_point(points, "", ""), ["sol", "Hyperion"])
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", ""), ["epsilon", "Babylon 5"])
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", "Babylon 5"), ["epsilon", "Babylon 5"])
	assert_eq(SpawnService.resolve_spawn_point({}, "", ""), [], "nowhere to spawn")
	assert_eq(SpawnService.resolve_spawn_point(points, "epsilon", "Hyperion"), [], "not offered there")


func test_a_destroyed_ships_crew_respawn_on_the_nearest_carrier() -> void:
	var carrier := _ship(&"b5:hyperion", b5, 1000)
	carrier.is_capital = true
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var before := _crew_of(carrier).size()
	fighter.spawn_crew(Character.pilot_data("Alpha 1", zeta.faction_id, 0, galaxy.ids.next_pilot()))
	fighter.destroy()
	assert_eq(_crew_of(carrier).size(), before + 1, "the pilot is aboard the carrier again")


func test_with_no_respawn_the_crew_stay_dead() -> void:
	galaxy.spawns.rules = RespawnRules.new()
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	var carrier := _ship(&"b5:hyperion", b5, 1000)
	carrier.is_capital = true
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var before := _crew_of(carrier).size()
	fighter.spawn_crew(Character.pilot_data("Alpha 1", zeta.faction_id, 0, galaxy.ids.next_pilot()))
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
	return fighter.spawn_crew(Character.pilot_data("Alpha 1", zeta.faction_id, 0, galaxy.ids.next_pilot()))


func test_a_pilot_who_dies_with_their_ship_leaves_their_wing() -> void:
	galaxy.spawns.rules = RespawnRules.new()
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE
	var carrier := _carrier_with_wings()
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot_id)
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)
	assert_eq(galaxy.state.air_groups.wings(carrier.ship_id), PackedStringArray(["Zeta Wing"]),
			"the wing itself stays")


func test_a_pilot_with_no_carrier_to_respawn_aboard_leaves_their_wing() -> void:
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(99, "Zeta Wing", pilot_id)  # Their carrier is in another system.
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)


func test_a_pilot_who_respawns_keeps_their_wing() -> void:
	# Same pilot ID aboard the carrier (Character.serialize); the owner: the
	# wing is theirs wherever they respawn.
	var carrier := _carrier_with_wings()
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(77, "Zeta Wing", pilot_id)  # Not this carrier's.
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 77)
	assert_eq(galaxy.zones.character_by_pilot_id(pilot_id).current_ship, carrier)


func _spawn_player(player_name: String) -> Character:
	b5.accept_players = true
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	galaxy.spawns._request_spawn(b5.faction_id, "", "")  # Offline: from this machine, the server.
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


func test_a_player_spawning_aboard_a_ship_with_no_air_group_joins_none() -> void:
	var carrier := _carrier_with_wings()
	var player := _spawn_player("Ivanova")
	assert_not_null(player, "spawned")
	assert_eq(galaxy.state.air_groups.carrier_of(player.pilot_id), 0)
	assert_eq(galaxy.state.air_groups.wings(carrier.ship_id), PackedStringArray(), "no wing is made")


func test_a_pilot_whose_carrier_is_full_leaves_their_wing() -> void:
	var carrier := _carrier_with_wings()
	carrier.get_node("Crew").max_crew = carrier.get_node("Crew").get_child_count()  # No room aboard.
	var fighter := _ship(&"b5:aurora_starfury", zeta)
	var pilot_id := _fighter_pilot(fighter).pilot_id
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot_id)
	fighter.destroy()
	assert_eq(galaxy.state.air_groups.carrier_of(pilot_id), 0)
