extends GutTest
## PvP (`b5:pvp`, owner 2026-12-06): Ran only, Babylon 5 by Epsilon III and
## its gate, the four wings of Babylon 5's air group fighting each other (arena), B5 invulnerable, no
## hyperspace (so the gate refuses to open).

const WINGS := ["Alpha Wing", "Beta Wing", "Delta Wing", "Zeta Wing"]

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _scenario() -> Scenario:
	return load(Content.path_of(&"b5:pvp")) as Scenario


func _build() -> System:
	galaxy.scenario_id = &"b5:pvp"
	assert_true(galaxy.start_new_world())
	return galaxy.zones.system_for_content(&"b5:ran")


func _named(system: System, ship_name: String) -> SpaceObject:
	for o in system.get_objects():
		if o.name == ship_name:
			return o
	return null


func test_pvp_scenario_is_valid() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var pvp := load(registry.path_of(&"b5:pvp")) as Scenario
	assert_not_null(pvp)
	if pvp == null:
		return
	assert_eq(ScenarioLoader.validate(pvp, registry), PackedStringArray())
	assert_eq(pvp.title, "PvP")
	assert_has(ScenarioLoader.choices(registry), [&"b5:pvp", "PvP"], "a game type")


func test_players_join_babylon_5_and_it_has_no_wing_factions() -> void:
	# Carrier air groups slice 4 (owner, 2026-12-16): wings are Babylon 5's air
	# group, not factions.
	var factions := ScenarioLoader.build_factions(_scenario())
	var b5 := factions.find_by_name("Babylon 5")
	assert_not_null(b5)
	if b5:
		assert_true(b5.accept_players, "players join Babylon 5, then pick a wing of its air group")
	for f: Faction in factions.all():
		assert_false(f.resource_name.ends_with(" Wing"), f.resource_name + ": wings are air groups now, not factions")


func test_babylon_5s_air_group_is_four_empty_wings_players_pick_from() -> void:
	assert_true(_scenario().players_pick_wing)
	var ran := _build()
	assert_true(galaxy.spawns.players_pick_wing, "the server's join rules")
	var b5 := _named(ran, "Babylon 5")
	assert_not_null(b5)
	if b5 == null:
		return
	assert_eq(galaxy.state.air_groups.wings(b5.ship_id), PackedStringArray(WINGS))
	for wing in WINGS:
		assert_eq(galaxy.state.air_groups.pilots(b5.ship_id, wing), [] as Array[int], wing)


func _spawn(player_name: String, wing: String) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", multiplayer.get_unique_id())
	galaxy.spawns._request_spawn(galaxy.factions.find_by_name("Babylon 5").faction_id, "", "", wing)
	return galaxy.zones.player_character(players.get_node(player_name).player_id)


func test_players_in_different_wings_fight_each_other() -> void:
	# Owner, 2026-12-16: in the arena, the wings of one air group are hostile.
	var ran := _build()
	var b5 := _named(ran, "Babylon 5")
	var alpha := _spawn("Ivanova", "Alpha Wing")
	# One player per peer, and offline there is one: Beta's pilot joins as a
	# second player's spawn would (SpawnService.join_air_group).
	var beta: Character = null
	if b5:
		beta = b5.spawn_crew(Character.pilot_data("Garibaldi", alpha.faction_id if alpha else 0, 0,
				galaxy.ids.next_pilot()))
		galaxy.spawns.join_air_group(b5, beta, "Beta Wing")
	assert_not_null(alpha, "spawned")
	assert_not_null(beta, "spawned")
	if alpha == null or beta == null or b5 == null:
		return
	assert_eq(galaxy.state.air_groups.wing_of(alpha.pilot_id), "Alpha Wing")
	assert_eq(galaxy.state.air_groups.wing_of(beta.pilot_id), "Beta Wing")
	assert_eq(ShipLaunch.launch(b5, beta, galaxy.ids), "", "Beta launches")
	var beta_flying := galaxy.zones.character_by_pilot_id(beta.pilot_id)  # A new node, in the fighter.
	var fighter := beta_flying.current_ship
	assert_ne(fighter, b5, "out in a fighter")
	assert_true(Hostility.hostile_to(alpha, fighter, ran.arena), "another wing")
	assert_false(Hostility.hostile_to(alpha, b5, ran.arena), "Babylon 5 is no wing's")
	assert_false(Hostility.hostile_to(beta_flying, b5, ran.arena))


func test_only_ran_is_loaded_and_it_is_an_arena() -> void:
	var ran := _build()
	assert_not_null(ran)
	if ran == null:
		return
	assert_eq(galaxy.zones.systems().size(), 1, "Ran only")
	assert_null(galaxy.zones.hyperspace(), "no hyperspace")
	assert_true(ran.arena, "its wings fight each other")
	assert_true(ran.players_use_any_console)


func test_babylon_5_is_invulnerable_and_crewed() -> void:
	var ran := _build()
	if ran == null:
		return
	var b5 := _named(ran, "Babylon 5") as Ship
	assert_not_null(b5)
	if b5 == null:
		return
	assert_true(b5.invulnerable)
	assert_not_null(b5.get_node("Consoles/StationCommand").occupant, "a commander")
	assert_not_null(b5.get_node("Consoles/DeckControl").occupant, "deck control, so fighters launch")


func test_the_gate_refuses_to_open() -> void:
	var ran := _build()
	if ran == null:
		return
	var gate := _named(ran, "Babylon 5 Jump Gate")
	assert_not_null(gate)
	if gate == null:
		return
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	ran.add_ship(fighter)
	fighter.place(Transform3D(Basis(), gate.global_position + Vector3(0, 0, 2000)))
	fighter.faction_id = galaxy.factions.find_by_name("Babylon 5").faction_id
	var control := gate.get_component(JumpGateControl) as JumpGateControl
	assert_eq(control.refusal_for(fighter), "no hyperspace to jump to")
