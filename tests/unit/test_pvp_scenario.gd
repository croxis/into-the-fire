extends GutTest
## PvP (`b5:pvp`, owner 2026-12-06): Ran only, Babylon 5 by Epsilon III and
## its gate, the four wings fighting each other (arena), B5 invulnerable, no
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


func test_the_four_wings_accept_players_and_fight_each_other() -> void:
	var pvp := _scenario()
	assert_not_null(pvp)
	if pvp == null:
		return
	var factions := ScenarioLoader.build_factions(pvp)
	for wing in WINGS:
		var f := factions.find_by_name(wing)
		assert_not_null(f, wing)
		if f:
			assert_true(f.accept_players, wing)
			assert_eq(f.parent_faction, factions.find_by_name("Babylon 5"), wing + " is B5's")
	assert_true(Hostility.hostile(factions.find_by_name("Alpha Wing"), factions.find_by_name("Zeta Wing"), true),
			"in an arena")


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
	fighter.faction_id = galaxy.factions.find_by_name("Alpha Wing").faction_id
	var control := gate.get_component(JumpGateControl) as JumpGateControl
	assert_eq(control.refusal_for(fighter), "no hyperspace to jump to")
