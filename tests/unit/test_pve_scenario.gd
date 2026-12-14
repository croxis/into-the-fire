extends GutTest
## PvE (`b5:pve`, owner 2026-12-06): Ran only, Babylon 5 by Epsilon III and its
## gate, the four wings allies defending B5 against waves of Raiders that come
## out of the gate. B5 can be hurt (the game is lost when its hull reaches 0).
## Raider fighters fly their own model (test_raider_fighter.gd); carriers are
## tinted Hyperions.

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


func test_the_wings_are_allies_and_raiders_are_everyones_enemy() -> void:
	var pve := _scenario()
	assert_not_null(pve)
	if pve == null:
		return
	var factions := ScenarioLoader.build_factions(pve)
	var b5 := factions.find_by_name("Babylon 5")
	var raiders := factions.find_by_name("Raiders")
	assert_not_null(raiders)
	if raiders == null:
		return
	assert_false(raiders.accept_players, "players defend")
	assert_true(Hostility.hostile(raiders, b5, false), "Raiders attack Babylon 5")
	for wing in WINGS:
		var f := factions.find_by_name(wing)
		assert_not_null(f, wing)
		if f == null:
			continue
		assert_true(f.accept_players, wing)
		assert_eq(f.parent_faction, b5, wing + " is B5's")
		assert_true(Hostility.hostile(raiders, f, false), wing + " fights Raiders")
		assert_false(Hostility.hostile(f, factions.find_by_name("Alpha Wing"), false), wing + " is Alpha's ally")
	assert_not_null(raiders.get_doctrine(), "Raider carriers launch their fighters")
	# Owner 2026-12-13: B5's wings engage as far out as the Raiders do, so
	# they meet Raiders attacking the station (the 5 km default left them idle).
	var defence := b5.get_doctrine()
	assert_not_null(defence)
	if defence:
		assert_eq(defence.intercept_range, raiders.get_doctrine().intercept_range, "B5 engages as far out as the Raiders")
		for wing in WINGS:
			assert_eq(factions.find_by_name(wing).get_doctrine(), defence, wing + " uses B5's doctrine")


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


func test_raider_carrier_is_a_tinted_hyperion_launching_raider_fighters() -> void:
	var carrier := autofree(Content.instantiate(&"b5:raider_carrier")) as Ship
	assert_not_null(carrier)
	if carrier == null:
		return
	assert_true(carrier.is_capital)
	assert_eq(carrier.launch_ship_id, &"b5:raider_fighter")
	assert_not_null(carrier.get_node_or_null("HullTint"))


## Eight NPC defenders alone lose the station (in waves 7 to 9, 30 to 44 minutes,
## when tuned 2026-12-13; with one more Raider a wave they held it): it needs players.
func test_each_wave_brings_two_more_raiders() -> void:
	var rules := (load(Content.path_of(&"b5:pve")) as Scenario).waves
	assert_eq([rules.fighters_in(1), rules.fighters_in(2), rules.fighters_in(8)], [4, 6, 18])
