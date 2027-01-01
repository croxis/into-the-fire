extends GutTest
## Scenarios: a Resource describing the starting world, checked and built by
## ScenarioLoader.

const SYSTEM := &"t:system"
const SHIP := &"t:ship"

var content: ContentRegistry


func before_each() -> void:
	content = ContentRegistry.new()
	content.register(SYSTEM, &"system", "res://systems/system_template.tscn")
	content.register(SHIP, &"ship", "res://ships/Ship.tscn")
	content.register(&"b5:babylon_5", &"ship", "res://ships/earth alliance/babylon 5/babylon_5.tscn")


func _faction(faction_name: String, parent := "", players := false) -> ScenarioFaction:
	var f := ScenarioFaction.new()
	f.name = faction_name
	f.parent = parent
	f.accept_players = players
	return f


func _ship(ship_name: String, faction: String, id := SHIP) -> ScenarioShip:
	var s := ScenarioShip.new()
	s.content_id = id
	s.ship_name = ship_name
	s.system = SYSTEM
	s.faction = faction
	return s


func _crew(crew_name: String, faction := "", console := NodePath()) -> ScenarioCrew:
	var c := ScenarioCrew.new()
	c.name = crew_name
	c.faction = faction
	c.console = console
	return c


func _scenario() -> Scenario:
	var s := Scenario.new()
	s.factions.assign([_faction("Earth Alliance"), _faction("Babylon 5", "Earth Alliance"),
			_faction("Aircrew", "Babylon 5", true)])
	s.systems.assign([SYSTEM])
	return s


## A stand-in for a System: places ships as children, like System does.
func _fake_system() -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nfunc add_ship(s): add_child(s, true)\nfunc add_station(s): add_child(s, true)\n"
	script.reload()
	var system := Node3D.new()
	system.set_script(script)
	add_child_autofree(system)
	return system


## validate

func test_valid_scenario_has_no_errors() -> void:
	var s := _scenario()
	s.ships.assign([_ship("Hyperion", "Earth Alliance")])
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray())


func test_unknown_parent_faction() -> void:
	var s := _scenario()
	s.factions.append(_faction("Psi Corps", "Psi Corps HQ"))
	assert_eq(ScenarioLoader.validate(s, content).size(), 1)


func test_duplicate_faction_names() -> void:
	var s := _scenario()
	s.factions.append(_faction("Aircrew"))
	assert_eq(ScenarioLoader.validate(s, content).size(), 1)


func test_unknown_content_ids() -> void:
	var s := _scenario()
	s.systems.append(&"t:missing_system")
	s.ships.assign([_ship("Ghost", "Earth Alliance", &"t:missing_ship")])
	assert_eq(ScenarioLoader.validate(s, content).size(), 2)


func test_content_of_the_wrong_kind() -> void:
	# Any registered ID used to pass: here a ship is listed as a system and a scenario as a ship.
	content.register(&"t:gate", &"object", "res://ships/jump_gates/four_pylon/jump_gate.tscn")
	content.register(&"t:scenario", &"scenario", "res://content/scenarios/sandbox.tres")
	var s := _scenario()
	s.systems.append(SHIP)
	s.ships.assign([_ship("Gate", "Earth Alliance", &"t:gate"), _ship("Odd", "Earth Alliance", &"t:scenario")])
	var errors := ScenarioLoader.validate(s, content)
	assert_eq(errors.size(), 2, "the gate (an object) is fine: %s" % [errors])
	assert_string_contains(errors[0], "of kind 'ship', not 'system'")
	assert_string_contains(errors[1], "of kind 'scenario'")


func test_crew_only_on_ships() -> void:
	# Objects like jump gates are never crewed (owner, 2026-12-04); populate ignored their crew.
	content.register(&"t:gate", &"object", "res://ships/jump_gates/four_pylon/jump_gate.tscn")
	var s := _scenario()
	var gate := _ship("Gate", "Earth Alliance", &"t:gate")
	gate.crew.assign([_crew("Keeper")])
	s.ships.assign([gate])
	var errors := ScenarioLoader.validate(s, content)
	assert_eq(errors.size(), 1)
	assert_string_contains(errors[0], "takes no crew")


func test_wings_only_on_ships() -> void:
	# A jump gate carries no air group.
	content.register(&"t:gate", &"object", "res://ships/jump_gates/four_pylon/jump_gate.tscn")
	var s := _scenario()
	var gate := _ship("Gate", "Earth Alliance", &"t:gate")
	gate.wings = PackedStringArray(["Zeta Wing"])
	s.ships.assign([gate])
	var errors := ScenarioLoader.validate(s, content)
	assert_eq(errors.size(), 1)
	assert_string_contains(errors[0], "has no air group")


func test_ship_in_a_system_not_listed() -> void:
	var s := _scenario()
	var ship := _ship("Lost", "Earth Alliance")
	ship.system = &"t:elsewhere"
	s.ships.assign([ship])
	assert_eq(ScenarioLoader.validate(s, content).size(), 1)


func test_rules_only_for_the_scenarios_systems() -> void:
	var s := _scenario()
	s.arena_systems.assign([&"t:elsewhere"])
	s.any_console_systems.assign([SYSTEM])
	var errors := ScenarioLoader.validate(s, content)
	assert_eq(errors.size(), 1)
	assert_string_contains(errors[0] if errors else "", "t:elsewhere")


func test_a_ship_is_on_rails_or_near_a_body_not_both() -> void:
	var s := _scenario()
	var ship := _ship("Both", "Earth Alliance")
	ship.rails_body = &"babylon_5"
	ship.near_body = &"babylon_5"
	s.ships.assign([ship])
	assert_eq(ScenarioLoader.validate(s, content).size(), 1)


func test_a_post_needs_a_body_to_be_beside() -> void:
	var s := _scenario()
	var ship := _ship("Guard", "Earth Alliance")
	ship.is_its_post = true
	s.ships.assign([ship])
	assert_eq(ScenarioLoader.validate(s, content).size(), 1)
	ship.near_body = &"babylon_5"
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray())


func test_a_stations_planet_must_be_listed_once() -> void:
	var s := _scenario()
	var station := _ship("Shop", "Earth Alliance")
	station.economy_body = &"europa"
	s.ships.assign([station])
	assert_eq(ScenarioLoader.validate(s, content),
			PackedStringArray(["ship 'Shop': trades for body 'europa', which has no economy in the scenario"]))
	var europa := BodyEconomy.new()
	europa.body_id = &"europa"
	europa.civilian_population = -1
	s.bodies.assign([europa, europa])
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray([
			"body 'europa': civilian population is below 0", "body 'europa': civilian population is below 0",
			"body 'europa' has two economies"]))


func test_one_station_trades_for_a_body_and_its_tuning_makes_sense() -> void:
	var s := _scenario()
	var europa := BodyEconomy.new()
	europa.body_id = &"europa"
	europa.stock_hours = -1.0
	europa.full_efficiency_population = 1
	s.bodies.assign([europa])
	var a := _ship("A", "Earth Alliance")
	a.economy_body = &"europa"
	var b := _ship("B", "Earth Alliance")
	b.economy_body = &"europa"
	s.ships.assign([a, b])
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray([
			"body 'europa': stock hours are below 0", "body 'europa': full efficiency population must be over 1",
			"ship 'B': body 'europa' already trades at 'A'"]))


func test_a_hangar_stocks_only_ships() -> void:
	var s := _scenario()
	var station := _ship("Shop", "Earth Alliance")
	station.hangar_stock = {SYSTEM: 1, SHIP: -2}
	s.ships.assign([station])
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray([
			"ship 'Shop': its hangar holds 't:system', which is not a ship",
			"ship 'Shop': its hangar holds -2 of 't:ship'"]))


func test_unknown_factions_on_ships_and_crew() -> void:
	var s := _scenario()
	var ship := _ship("Narn cruiser", "Narn Regime")
	ship.crew.assign([_crew("G'Kar", "Narn Regime")])
	s.ships.assign([ship])
	assert_eq(ScenarioLoader.validate(s, content).size(), 2)


## build_factions

func test_build_factions_keeps_tree_and_flags() -> void:
	var s := _scenario()
	s.factions[1].doctrine = FactionDoctrine.new()
	s.factions[1].doctrine.hyperspace_patrol = 2
	var registry := ScenarioLoader.build_factions(s)

	assert_eq(registry.size(), 3)
	var aircrew := registry.find_by_name("Aircrew")
	assert_true(aircrew.accept_players)
	assert_eq(aircrew.parent_faction, registry.find_by_name("Babylon 5"))
	assert_eq(registry.find_by_name("Babylon 5").doctrine.hyperspace_patrol, 2)
	assert_ne(registry.find_by_name("Babylon 5").doctrine, s.factions[1].doctrine,
			"a copy: the world must not change the scenario resource")


func test_exclusions_from_the_shared_picture_are_loaded() -> void:
	# Fog of war: covert factions and ships, set in the scenario.
	var s := _scenario()
	s.factions[2].excluded_from_picture = true  # Aircrew.
	var covert := _ship("Black Omega", "Aircrew")
	covert.excluded_from_picture = true
	s.ships.assign([_ship("Picket", "Aircrew"), covert])
	var registry := ScenarioLoader.build_factions(s)
	assert_true(registry.find_by_name("Aircrew").excluded_from_picture)
	assert_false(registry.find_by_name("Babylon 5").excluded_from_picture)
	var ships := ScenarioLoader.populate(s, content, registry, {SYSTEM: _fake_system()}, WorldIds.new(), 1)
	assert_false(ships[0].excluded_from_picture)
	assert_true(ships[1].excluded_from_picture)


func test_relations_are_loaded_by_faction_id() -> void:
	var s := _scenario()
	s.factions.append(_faction("Narn Regime"))
	s.factions[3].relations = {"Earth Alliance": -10}
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray())
	var registry := ScenarioLoader.build_factions(s)
	var ea := registry.find_by_name("Earth Alliance")
	assert_eq(Hostility.score(ea, registry.find_by_name("Narn Regime")), -10)


func test_bad_relations_are_reported() -> void:
	var s := _scenario()
	s.factions.append(_faction("Narn Regime"))
	s.factions[3].relations = {"Vorlons": -10, "Narn Regime": 3, "Earth Alliance": ScenarioLoader.SCORE_LIMIT + 1}
	assert_eq(ScenarioLoader.validate(s, content).size(), 3, "unknown, itself, out of range")


func test_a_pair_is_listed_once_or_alike_and_only_its_relations_lock() -> void:
	var s := _scenario()
	s.factions.append(_faction("Narn Regime"))
	s.factions[0].relations = {"Narn Regime": -10}
	s.factions[3].relations = {"Earth Alliance": -10}
	assert_eq(ScenarioLoader.validate(s, content), PackedStringArray())
	s.factions[3].relations = {"Earth Alliance": -20}
	assert_eq(ScenarioLoader.validate(s, content).size(), 2, "one score, two numbers")
	s.factions[3].relations = {}
	s.factions[3].locked_relations = ["Earth Alliance"]
	assert_eq(ScenarioLoader.validate(s, content).size(), 1, "locked, but none listed there")


func test_no_relations_along_one_line_of_command() -> void:
	# A parent and its children never fight: neither way, nor across generations.
	var s := _scenario()
	s.factions[0].relations = {"Aircrew": -5}  # Earth Alliance toward its grand-child.
	s.factions[2].relations = {"Babylon 5": -5}  # Aircrew toward its parent.
	assert_eq(ScenarioLoader.validate(s, content).size(), 2)
	var siblings := _scenario()
	siblings.factions.append(_faction("Ops", "Babylon 5"))
	siblings.factions[3].relations = {"Aircrew": -3}  # Siblings: allowed.
	assert_eq(ScenarioLoader.validate(siblings, content), PackedStringArray())


func test_parent_may_be_listed_after_child() -> void:
	var s := Scenario.new()
	s.factions.assign([_faction("Aircrew", "Babylon 5"), _faction("Babylon 5")])
	var registry := ScenarioLoader.build_factions(s)
	assert_eq(registry.find_by_name("Aircrew").parent_faction, registry.find_by_name("Babylon 5"))


## populate

func test_populate_skips_ships_whose_system_did_not_load() -> void:
	# The world builder leaves out a system whose scene failed to load (it logs
	# that); its ships must not crash the rest of the world.
	var s := _scenario()
	s.ships.assign([_ship("Picket", "Aircrew")])
	var ships := ScenarioLoader.populate(s, content, ScenarioLoader.build_factions(s), {},
			WorldIds.new(), 1)
	assert_eq(ships.size(), 0)


func test_populate_places_ships_with_ids_and_factions() -> void:
	var s := _scenario()
	var hyperion := _ship("EASS Hyperion", "Earth Alliance")
	hyperion.position = Vector3(5800, 0, 0)
	s.ships.assign([_ship("Picket", "Aircrew"), hyperion])
	var registry := ScenarioLoader.build_factions(s)
	var system := _fake_system()
	var ids := WorldIds.new()

	var ships := ScenarioLoader.populate(s, content, registry, {SYSTEM: system}, ids, 1)

	assert_eq(ships.size(), 2)
	assert_eq(ships[1].get_parent(), system)
	assert_eq(String(ships[1].name), "EASS Hyperion")
	assert_eq(ships[1].position, Vector3(5800, 0, 0))
	assert_eq(ships[1].faction_id, registry.find_by_name("Earth Alliance").faction_id)
	assert_eq([ships[0].ship_id, ships[1].ship_id], [1, 2], "IDs come from the world")


func test_populate_makes_a_ship_invulnerable() -> void:
	# Owner, 2026-12-06: Babylon 5 can't be destroyed in PvP.
	var s := _scenario()
	var b5 := _ship("Babylon 5", "Babylon 5")
	b5.invulnerable = true
	s.ships.assign([b5, _ship("Picket", "Aircrew")])
	var ships := ScenarioLoader.populate(s, content, ScenarioLoader.build_factions(s),
			{SYSTEM: _fake_system()}, WorldIds.new(), 1)
	assert_true(ships[0].invulnerable)
	assert_false(ships[1].invulnerable, "only the ones marked")


func test_populate_spawns_crew_in_their_factions() -> void:
	var s := _scenario()
	var ship := _ship("Picket", "Aircrew")
	ship.crew.assign([_crew("Warren Keffer")])
	s.ships.assign([ship])
	var registry := ScenarioLoader.build_factions(s)
	var ids := WorldIds.new()

	var placed := ScenarioLoader.populate(s, content, registry, {SYSTEM: _fake_system()}, ids, 1)

	var crew := placed[0].get_crew()
	assert_eq(crew.size(), 1)
	assert_eq(String(crew[0].name), "Warren Keffer")
	var aircrew := registry.find_by_name("Aircrew")
	assert_eq(crew[0].faction_id, aircrew.faction_id, "no crew faction: the ship's")
	assert_has(aircrew.member_ids, crew[0].pilot_id)
	assert_eq(crew[0].pilot_id, 1, "pilot IDs come from the world too")


func test_populate_puts_crew_with_a_wing_in_their_carriers_air_group() -> void:
	# Carrier air groups: a crew member's wing is a wing of the ship they start
	# aboard (owner, 2026-12-14).
	var s := _scenario()
	var station := _ship("Babylon 5", "Babylon 5", &"b5:babylon_5")
	var pilot := _crew("Warren Keffer")
	pilot.wing = "Zeta Wing"
	station.crew.assign([pilot, _crew("Ivanova")])
	s.ships.assign([station])
	var groups := AirGroups.new()

	var placed := ScenarioLoader.populate(s, content, ScenarioLoader.build_factions(s),
			{SYSTEM: _fake_system()}, WorldIds.new(), 1, groups)

	var crew := placed[0].get_crew()
	assert_eq(groups.pilots(placed[0].ship_id, "Zeta Wing"), [crew[0].pilot_id] as Array[int])
	assert_eq(groups.carrier_of(crew[1].pilot_id), 0, "no wing: in no air group")
	assert_eq(crew[0].wing, "Zeta Wing", "on their character too, for clients (arena HUD)")
	assert_eq(crew[0].wing_carrier_id, placed[0].ship_id)


func test_populate_names_a_ships_empty_wings_first() -> void:
	# Testbox (owner, 2026-12-16): wings with no NPC pilot yet, for players,
	# named before any crew's wing.
	var s := _scenario()
	var station := _ship("Babylon 5", "Babylon 5", &"b5:babylon_5")
	station.wings = PackedStringArray(["Alpha Wing", "Zeta Wing"])
	var pilot := _crew("Warren Keffer")
	pilot.wing = "Delta Wing"
	station.crew.assign([pilot])
	s.ships.assign([station])
	var groups := AirGroups.new()

	var placed := ScenarioLoader.populate(s, content, ScenarioLoader.build_factions(s),
			{SYSTEM: _fake_system()}, WorldIds.new(), 1, groups)

	assert_eq(groups.wings(placed[0].ship_id), PackedStringArray(["Alpha Wing", "Zeta Wing", "Delta Wing"]))
	assert_eq(groups.pilots(placed[0].ship_id, "Zeta Wing"), [] as Array[int])


func test_populate_seats_crew_at_their_console() -> void:
	var s := _scenario()
	var station := _ship("Babylon 5", "Babylon 5", &"b5:babylon_5")
	station.crew.assign([_crew("Commander", "", NodePath("Consoles/StationCommand"))])
	s.ships.assign([station])
	var registry := ScenarioLoader.build_factions(s)

	var placed := ScenarioLoader.populate(s, content, registry, {SYSTEM: _fake_system()}, WorldIds.new(), 1)

	var console: Console = placed[0].get_node("Consoles/StationCommand")
	assert_eq(String(console.occupant.name), "Commander")


## Scenes to load before building

func test_scene_paths_are_systems_then_each_ship_once() -> void:
	var s := _scenario()
	s.ships.assign([_ship("A", "Babylon 5"), _ship("Station", "Babylon 5", &"b5:babylon_5"),
			_ship("B", "Babylon 5")])
	assert_eq(ScenarioLoader.scene_paths(s, content), PackedStringArray([
			"res://systems/system_template.tscn",
			"res://ships/Ship.tscn",
			"res://ships/earth alliance/babylon 5/babylon_5.tscn"]))


func test_scene_paths_skip_unknown_content() -> void:
	var s := _scenario()
	s.ships.assign([_ship("A", "Babylon 5", &"t:nothing")])
	assert_eq(ScenarioLoader.scene_paths(s, content),
			PackedStringArray(["res://systems/system_template.tscn"]))


## The shipped Sandbox scenario

func test_sandbox_scenario_is_valid() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var sandbox := load(registry.path_of(&"b5:sandbox")) as Scenario
	assert_not_null(sandbox)
	assert_eq(ScenarioLoader.validate(sandbox, registry), PackedStringArray())


func test_world_ids_start_at_one_and_never_repeat() -> void:
	var ids := WorldIds.new()
	assert_eq([ids.next_ship(), ids.next_ship(), ids.next_pilot()], [1, 2, 1])


func test_sandbox_factions_are_earth_alliance_earthforce_and_babylon_5() -> void:
	# Owner, 2026-12-14: Babylon 5 sits in the Earth Alliance's military,
	# Earthforce; players may join any of the three; no wings (they become
	# carrier air groups later); no Narn for now.
	var sandbox := load(Content.path_of(&"b5:sandbox")) as Scenario
	var parents := {}
	for f in sandbox.factions:
		parents[f.name] = f.parent
	assert_eq_deep(parents, {
		"Earth Alliance": "", "Earthforce": "Earth Alliance", "Babylon 5": "Earthforce", "Raiders": "",
		# Io's trade station is part of the Colonies, no faction of its own (owner, 2026-12-22).
		"Proxima Colony": "Earth Alliance",  # Owner, 2026-12-24.
		"Interplanetary Expeditions": "Earth Alliance",  # Owner, 2026-12-25.
		"Jovian Colonies": "Earth Alliance",  # Io, Europa, Ganymede and Callisto stations (#33).
		"Centauri": "",  # No player may join it yet (owner, 2026-12-31).
		"Centauri Royal Navy": "Centauri",  # Its military, closed too.
		"Narn": "",  # Not joinable yet (owner, 2026-12-31).
		"Narn Military": "Narn",
		# Not joinable yet (owner, 2026-12-31): the Minbari castes, and the three others.
		"Minbari": "", "Minbari Worker Caste": "Minbari", "Minbari Warrior Caste": "Minbari",
		"Minbari Religious Caste": "Minbari", "Shadows": "", "Vorlons": "", "Firstones": ""})
	var factions := ScenarioLoader.build_factions(sandbox)
	for faction_name in ["Earth Alliance", "Earthforce", "Babylon 5", "Raiders", "Jovian Colonies", "Proxima Colony",
			"Interplanetary Expeditions"]:
		var f := factions.find_by_name(faction_name)
		assert_not_null(f, faction_name)
		if f:
			assert_true(f.accept_players, "%s takes players" % faction_name)  # The Raiders too (#59, owner 2026-12-22).


func test_sandbox_hyperion_guards_the_jovian_moons_for_earthforce() -> void:
	# Owner, 2026-12-22: the Hyperion is Earthforce's, parked by Io Station
	# (patrolling the moons itself is a later slice), with a captain on the
	# bridge so its commander sends its Starfuries out, and Earthforce's general
	# aboard as its leader.
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	var hyperion := sol.get_node_or_null("ships/EASS Hyperion") as Ship
	assert_not_null(hyperion, "the Hyperion is in Sol")
	if hyperion == null:
		return
	var io := sol.get_node("ships/Io Trade Station") as Ship
	assert_lt(hyperion.global_position.distance_to(io.global_position), 20000.0, "near Io Station")
	assert_eq(hyperion.faction.resource_name, "Earthforce")
	assert_not_null(hyperion.faction.doctrine, "Earthforce patrols")
	assert_eq(galaxy.state.air_groups.pilots(hyperion.ship_id, "Hyperion Wing").size(), 3,
			"three pilots for its Starfuries")
	var bridge := hyperion.get_node("Consoles/Bridge") as Console
	assert_not_null(bridge.occupant, "a captain on the bridge")
	if bridge.occupant:
		assert_eq(bridge.occupant.rank_name(), "Captain")
	sol.fill_consoles()
	for id in galaxy.state.air_groups.pilots(hyperion.ship_id, "Hyperion Wing"):
		var pilot := galaxy.zones.character_by_pilot_id(id)
		assert_null(pilot.current_console if pilot else null,
				"its fighter pilots aren't seated at its consoles: they fly")
	var helm := hyperion.get_node("Consoles/Helm") as Console
	assert_not_null(helm.occupant, "a helmsman, so it stays parked")
	if helm.occupant:
		assert_eq(galaxy.state.air_groups.wing_of(helm.occupant.pilot_id), "")
	var general: Character = null
	for c in hyperion.get_crew():
		if c.rank_name() == "General":
			general = c
	assert_not_null(general, "Earthforce's general is aboard")
	if general:
		assert_eq(galaxy.factions.find_by_name("Earthforce").leader_id, general.pilot_id,
				"and leads Earthforce")
		assert_eq(general.faction.resource_name, "Earthforce")


func test_sandbox_earth_alliance_players_start_at_any_station_below_it() -> void:
	# Owner, 2026-12-22: the Hyperion is Earthforce's now, so the Earth Alliance
	# has no ship of its own to start at: its players may start at any station
	# of a faction below it, but the moons' (owner, 2026-12-27).
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var names: Array = []
	var points: Dictionary = galaxy.spawns.spawn_points(galaxy.factions.find_by_name("Earth Alliance"))
	for system_name: String in points:
		names.append_array(points[system_name])
	for station in ["Babylon 5", "Io Trade Station"]:
		assert_has(names, station)
	assert_does_not_have(names, "Europa Trade Station")
	assert_does_not_have(names, "EASS Hyperion", "stations only: not a ship below it")
	var b5_points: Dictionary = galaxy.spawns.spawn_points(galaxy.factions.find_by_name("Babylon 5"))
	var b5_names: Array = []
	for system_name: String in b5_points:
		b5_names.append_array(b5_points[system_name])
	assert_eq(b5_names, ["Babylon 5"], "Babylon 5's players start there alone (owner, 2026-12-31)")


func test_a_crew_member_may_lead_their_faction_once() -> void:
	var registry := ContentRegistry.new()
	var scenario := Scenario.new()
	scenario.factions.append(_faction("Earth Alliance", ""))
	for i in 2:
		var ship := ScenarioShip.new()
		ship.ship_name = "Ship %d" % i
		ship.faction = "Earth Alliance"
		var crew := ScenarioCrew.new()
		crew.name = "General %d" % i
		crew.leader = true
		ship.crew.append(crew)
		scenario.ships.append(ship)
	var problems := ScenarioLoader.validate(scenario, registry)
	assert_true(Array(problems).any(func(p: String) -> bool: return "leader" in p),
			"two leaders for one faction: %s" % [problems])


func test_sandbox_babylon_5s_air_group_is_four_wings() -> void:
	# Owner, 2026-12-15: Alpha, Beta, Delta and Zeta Wing, all aboard Babylon 5
	# in its faction. Zeta is the three former Zeta Wing pilots; the others
	# have PvE's two pilots each.
	var sandbox := load(Content.path_of(&"b5:sandbox")) as Scenario
	var wings := {}
	for ship in sandbox.ships:
		if ship.content_id in [&"b5:ea_trade_station", &"b5:hyperion", &"b5:raider_carrier"]:
			continue  # Their own wings: test_station_shuttles.gd, the Hyperion below, test_raid_save.gd.
		for crew in ship.crew:
			if crew.wing and crew.wing != "B5 Cargo Flight":  # Shuttle pilots: test_station_shuttles.gd.
				assert_eq(ship.content_id, &"b5:babylon_5", "%s is aboard Babylon 5" % crew.name)
				assert_eq(crew.faction, "", "%s is in the ship's faction" % crew.name)
				wings.get_or_add(crew.wing, []).append(crew.name)
	assert_eq_deep(wings, {
		"Alpha Wing": ["Rhys Calder", "Anya Petrova"],
		"Beta Wing": ["Kwame Osei", "Lena Marsh"],
		"Delta Wing": ["Tomas Reyes", "Hana Sato"],
		"Zeta Wing": ["Warren Keffer", "Doe John", "Susan B. Anntonny"]})


func test_sandbox_raiders_are_hostile_and_have_one_carrier() -> void:
	# Owner, 2026-12-14: a faction now; they prey on poorly defended
	# transports once the economy has some.
	var sandbox := load(Content.path_of(&"b5:sandbox")) as Scenario
	var factions := ScenarioLoader.build_factions(sandbox)
	assert_true(Hostility.at_war(factions.find_by_name("Babylon 5"), factions.find_by_name("Raiders")))
	var raiders := []
	for s in sandbox.ships:
		if s.faction == "Raiders":
			raiders.append(s.content_id)
		assert_ne(s.faction, "Narn Regime", s.ship_name)
	assert_eq(raiders, [&"b5:raider_carrier"], "one carrier (owner, 2026-12-22)")


func test_sandbox_babylon_5_can_be_destroyed() -> void:
	# Owner, 2026-12-14: not invulnerable, and losing it doesn't end the game.
	var sandbox := load(Content.path_of(&"b5:sandbox")) as Scenario
	var b5: Array = sandbox.ships.filter(func(s: ScenarioShip) -> bool: return s.content_id == &"b5:babylon_5")
	assert_eq(b5.size(), 1)
	if b5.size() == 1:
		assert_false(b5[0].invulnerable)
		assert_false(b5[0].loses_game)


func test_the_hosts_game_types_are_the_contents_scenarios() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var choices := ScenarioLoader.choices(registry)
	var ids := choices.map(func(c: Array) -> StringName: return c[0])
	assert_has(ids, &"b5:sandbox")
	assert_has(ids, &"b5:testbox")
	assert_has(choices, [&"b5:sandbox", "Sandbox"], "named by its title")


func test_the_main_menu_offers_them_and_hosts_the_choice() -> void:
	# Not added to the tree: its _ready applies window settings.
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	menu._fill_game_types()
	var button: OptionButton = menu.get_node(menu.GAME_TYPE)
	assert_eq(button.item_count, ScenarioLoader.choices(Content.registry).size())
	assert_ne(button.selected, -1, "one is chosen")
	for i in button.item_count:
		if button.get_item_metadata(i) == &"b5:testbox":
			button.select(i)
	assert_eq(menu.chosen_scenario(), &"b5:testbox")
	menu.free()
