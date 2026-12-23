extends GutTest
## PvE (`b5:pve`, owner 2026-12-06): Ran only, Babylon 5 by Epsilon III and its
## gate, its air group's four wings (players among them) defending B5 against
## waves of Raiders that come out of the gate. B5 can be hurt (the game is lost when its hull reaches 0).
## Raider fighters fly their own model (test_raider_fighter.gd), carriers
## theirs (test_raider_carrier.gd).

const WINGS := ["Alpha Wing", "Beta Wing", "Delta Wing", "Zeta Wing"]

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _scenario() -> Scenario:
	return load(Content.path_of(&"b5:pve")) as Scenario


func _build() -> System:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world())
	return galaxy.zones.system_for_content(&"b5:ran")


func _named(system: System, ship_name: String) -> SpaceObject:
	for o in system.get_objects():
		if o.name == ship_name:
			return o
	return null


func test_pve_scenario_is_valid() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var pve := load(registry.path_of(&"b5:pve")) as Scenario
	assert_not_null(pve)
	if pve == null:
		return
	assert_eq(ScenarioLoader.validate(pve, registry), PackedStringArray())
	assert_eq(pve.title, "PvE")
	assert_has(ScenarioLoader.choices(registry), [&"b5:pve", "PvE"], "a game type")


func test_players_defend_babylon_5_and_raiders_are_everyones_enemy() -> void:
	var pve := _scenario()
	assert_not_null(pve)
	if pve == null:
		return
	var factions := ScenarioLoader.build_factions(pve)
	var b5 := factions.find_by_name("Babylon 5")
	var raiders := factions.find_by_name("Raiders")
	assert_not_null(raiders)
	if raiders == null or b5 == null:
		return
	assert_true(b5.accept_players, "players join Babylon 5, then pick a wing of its air group")
	assert_false(raiders.accept_players, "players defend")
	assert_true(Hostility.hostile(raiders, b5), "Raiders attack Babylon 5")
	for f: Faction in factions.all():
		assert_false(f.resource_name.ends_with(" Wing"), f.resource_name + ": wings are air groups now, not factions")
	assert_not_null(raiders.get_doctrine(), "Raider carriers launch their fighters")
	# Owner 2026-12-13: B5's pilots engage as far out as the Raiders do, so
	# they meet Raiders attacking the station (the 5 km default left them idle).
	var defence := b5.get_doctrine()
	assert_not_null(defence)
	if defence:
		assert_eq(defence.intercept_range, raiders.get_doctrine().intercept_range, "B5 engages as far out as the Raiders")


func test_babylon_5s_air_group_has_four_wings_of_two() -> void:
	# Owner 2026-12-15: PvE's four wings are Babylon 5's air group, its pilots
	# in Babylon 5's faction.
	var ran := _build()
	if ran == null:
		return
	var b5 := _named(ran, "Babylon 5") as Ship
	var groups := galaxy.state.air_groups
	assert_eq(groups.wings(b5.ship_id), PackedStringArray(WINGS))
	var b5_faction := galaxy.factions.find_by_name("Babylon 5")
	for wing in WINGS:
		var ids := groups.pilots(b5.ship_id, wing)
		assert_eq(ids.size(), 2, wing)
		for pilot: Character in b5.get_crew():
			if pilot.pilot_id in ids:
				assert_eq(pilot.faction, b5_faction, "%s of %s" % [pilot.name, wing])


func test_pve_players_pick_their_wing() -> void:
	# Owner 2026-12-15: PvE (and later PvP) players pick a wing at join;
	# Sandbox's are put in the smallest.
	assert_true(_scenario().players_pick_wing)
	assert_false((load(Content.path_of(&"b5:sandbox")) as Scenario).players_pick_wing)
	_build()
	assert_true(galaxy.spawns.players_pick_wing, "the server's join rules")


func test_only_ran_is_loaded_and_it_is_not_an_arena() -> void:
	var ran := _build()
	assert_not_null(ran)
	if ran == null:
		return
	assert_eq(galaxy.zones.systems().size(), 1, "Ran only")
	assert_null(galaxy.zones.hyperspace(), "no hyperspace: arrivals are scripted")
	assert_false(ran.arena, "the wings are allies")


func test_babylon_5_can_be_hurt_and_is_crewed() -> void:
	var ran := _build()
	if ran == null:
		return
	var b5 := _named(ran, "Babylon 5") as Ship
	assert_not_null(b5)
	if b5 == null:
		return
	assert_false(b5.invulnerable, "losing it ends the game")
	assert_not_null(b5.get_node("Consoles/StationCommand").occupant, "a commander")
	assert_not_null(b5.get_node("Consoles/DeckControl").occupant, "deck control, so fighters launch")
	assert_not_null(_named(ran, "Babylon 5 Jump Gate"), "the gate the Raiders come through")


func test_raider_fighter_is_the_raider_model() -> void:
	var fighter := autofree(Content.instantiate(&"b5:raider_fighter")) as Ship
	assert_not_null(fighter)
	if fighter == null:
		return
	assert_false(fighter.is_capital)
	assert_not_null(fighter.get_node_or_null("ra_fighter2"), "its own hull, not a stand-in")


func test_waves_bring_the_raider_carrier_launching_raider_fighters() -> void:
	var rules := (load(Content.path_of(&"b5:pve")) as Scenario).waves
	var carrier := autofree(Content.instantiate(rules.carrier_id)) as Ship
	assert_not_null(carrier)
	if carrier == null:
		return
	assert_true(carrier.is_capital)
	assert_eq(carrier.launch_ship_id, &"b5:raider_fighter")
	assert_not_null(carrier.get_node_or_null("ra_carrier"), "the owner's model, not a tinted Hyperion")


## Fewer Raiders than the two more a wave of 2026-12-13 (owner, 2026-12-22): the
## carrier with gunners cost eight NPC defenders the station in waves 4 to 6.
func test_each_wave_brings_one_more_raider() -> void:
	var rules := (load(Content.path_of(&"b5:pve")) as Scenario).waves
	assert_eq([rules.fighters_in(1), rules.fighters_in(2), rules.fighters_in(8)], [3, 4, 10])
