extends GutTest
## Names without ranks (#110): a character's name is only the name, and what players read has
## the rank's short title in front ("Lt Rhys Calder"), from the faction's ladder. And the crews
## of the Sandbox and Testbox: one wing commander in each fighter wing.

const RANKS := ["Crewman", "Petty Officer", "Ensign", "Lieutenant"]
const TITLES := ["Crewman", "PO", "Ens", "Lt"]

var galaxy: Galaxy
var system: System
var ea: Faction
var b5: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	ea.ranks = PackedStringArray(RANKS)
	ea.rank_titles = PackedStringArray(TITLES)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id


func _aboard(ship: Ship, pilot_name: String, rank: int, faction: Faction = ea) -> Character:
	var c := ship.spawn_crew(Character.pilot_data(pilot_name, faction.faction_id, 0, galaxy.ids.next_pilot(), 0, rank))
	faction.add_member(c)
	return c


func _fighter() -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	return ship


# The title --------------------------------------------------------------------

func test_a_name_is_shown_with_the_ranks_short_title() -> void:
	var c := _aboard(b5, "Rhys Calder", 3)
	assert_eq(c.titled_name(), "Lt Rhys Calder")
	assert_eq(String(c.name), "Rhys Calder", "the name is only the name")
	c.rank = 1
	assert_eq(c.titled_name(), "PO Rhys Calder")


func test_a_child_faction_uses_its_parents_titles_with_its_ladder() -> void:
	var station := galaxy.factions.create("Babylon 5", true, true, ea)
	assert_eq(station.rank_title(3), "Lt")
	station.ranks = PackedStringArray(["Dockhand"])  # Its own ladder, and no titles for it.
	assert_eq(station.rank_title(0), "", "never the parent's title for its own rank")


func test_a_company_without_titles_shows_names_only() -> void:
	var company := galaxy.factions.create("IPX", true, true, ea)
	company.ranks = PackedStringArray(["Trainee", "Pilot"])
	assert_eq(_aboard(b5, "Mira Castellane", 1, company).titled_name(), "Mira Castellane")


func test_a_rank_off_the_ladder_or_no_faction_has_no_title() -> void:
	assert_eq(ea.rank_title(9), "")
	assert_eq(ea.rank_title(-1), "")
	var c := _aboard(b5, "Nobody", 0)
	c.faction_id = FactionRegistry.NO_FACTION
	assert_eq(c.titled_name(), "Nobody")


func test_clients_are_sent_the_titles() -> void:
	var there := FactionRegistry.from_data(WorldReplicator.snapshot_of(galaxy.factions).factions)
	assert_eq(there.find_by_name("Earth Alliance").rank_title(3), "Lt")


# Where names are shown ----------------------------------------------------------

func test_every_list_of_people_shows_the_title() -> void:
	var fury := _fighter()
	_aboard(fury, "Rhys Calder", 3)
	assert_eq(ContactBrackets.label_of(fury), "Lt Rhys Calder", "a fighter's bracket")

	var captain := _aboard(b5, "Jeffrey Sinclair", 3)
	var hand := _aboard(b5, "Ines Halloran", 1)
	b5.ownership = ShipOwnership.for_faction(ea.faction_id)
	b5.ownership.captain_pilot_id = captain.pilot_id
	b5.ownership.allowed = PackedInt64Array([hand.pilot_id])
	var view := ShipCaptain.view(b5, captain)
	assert_eq(view.captain_name, "Lt Jeffrey Sinclair")
	assert_eq(view.crew[0].name, "PO Ines Halloran", "the crew list")
	var people := AccessPanel.people_of(b5, captain, view)
	assert_eq(people.map(func(p: Dictionary) -> String: return p.name), ["PO Ines Halloran"])

	b5.deck.queue_launch(hand, 0)
	assert_eq(b5.deck.view().launches.map(func(l: Dictionary) -> String: return l.name), ["PO Ines Halloran"],
			"deck control's list")

	ea.leader_id = captain.pilot_id
	assert_eq(FactionLeaders.leader_name(galaxy, ea), "Lt Jeffrey Sinclair (NPC)")


# The scenarios ------------------------------------------------------------------

func test_no_scenario_has_a_rank_in_a_name() -> void:
	var rank := RegEx.create_from_string(
			"^(Lt|Lieutenant|Ens|Ensign|PO|Cmdr|Commander|Capt|Captain|Gen|General)\\b")
	for id in Content.registry.ids(&"scenario"):
		for ship in (load(Content.path_of(id)) as Scenario).ships:
			for crew in ship.crew:
				assert_null(rank.search(crew.name), "%s: %s" % [id, crew.name])


func test_each_fighter_wing_has_one_lieutenant_who_commands_it() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var scenario := load(Content.path_of(id)) as Scenario
		assert_eq(ScenarioLoader.validate(scenario, Content.registry), PackedStringArray(), id)
		var ships: Array[ScenarioShip] = scenario.ships.duplicate()
		for arrival in scenario.arrivals:
			ships.append(arrival.ship)
		var wings := {}
		for i in ships.size():
			for crew in ships[i].crew:
				if crew.wing and not crew.wing.contains("Cargo"):
					wings.get_or_add("%d %s: %s" % [i, ships[i].ship_name, crew.wing], []).append(crew)
				else:
					assert_false(crew.wing_commander, crew.name)
		assert_gt(wings.size(), 4, id)
		for wing: String in wings:
			var leads: Array = wings[wing].filter(func(c: ScenarioCrew) -> bool: return c.wing_commander)
			assert_eq(leads.size(), 1, wing)
			assert_eq(leads.map(func(c: ScenarioCrew) -> String: return c.rank), ["Lieutenant"], wing)
			for c: ScenarioCrew in wings[wing]:
				if not c.wing_commander:
					assert_has(["Raider"] if wing.contains("Raider") else ["Ensign", "Petty Officer"], c.rank, c.name)


func test_the_military_and_the_raiders_have_a_title_for_every_rank() -> void:
	var factions := ScenarioLoader.build_factions(load(Content.path_of(&"b5:sandbox")))
	for side: String in ["Earth Alliance", "Earthforce", "Babylon 5", "Raiders"]:
		var f := factions.find_by_name(side)
		for i in f.get_ranks().size():
			assert_ne(f.rank_title(i), "", "%s: %s" % [side, f.rank_name(i)])
	assert_eq(factions.find_by_name("Babylon 5").rank_title(3), "Lt")
	assert_eq(factions.find_by_name("Interplanetary Expeditions").rank_title(1), "")


func test_a_scenario_with_faulty_titles_or_commanders_is_refused() -> void:
	var scenario := (load(Content.path_of(&"b5:testbox")) as Scenario).duplicate(true) as Scenario
	scenario.factions[0] = scenario.factions[0].duplicate()
	scenario.factions[0].rank_titles = PackedStringArray(["Lt"])
	var ship := ScenarioShip.new()
	ship.ship_name = "Test"
	ship.content_id = &"b5:hyperion"
	ship.system = scenario.systems[0]
	for wing in ["", "Red", "Red"]:
		var crew := ScenarioCrew.new()
		crew.name = "Somebody"
		crew.wing = wing
		crew.wing_commander = true
		ship.crew.append(crew)
	scenario.ships.append(ship)
	var errors := "\n".join(ScenarioLoader.validate(scenario, Content.registry))
	assert_string_contains(errors, "1 rank titles for 7 ranks")
	assert_string_contains(errors, "a wing commander in no wing")
	assert_string_contains(errors, "more than one wing commander in Red")


# The flag -----------------------------------------------------------------------

func test_a_wing_commander_stays_one_from_ship_to_ship() -> void:
	var crew := ScenarioCrew.new()
	crew.name = "Rhys Calder"
	crew.rank = "Lieutenant"
	crew.wing = "Alpha Wing"
	crew.wing_commander = true
	var c := WorldSpawner.spawn_crew(b5, ScenarioLoader.crew_record(crew, ea, galaxy.factions, galaxy.ids),
			galaxy.factions, 0)
	assert_true(c.wing_commander)
	assert_eq(c.rank, 3)
	var id := c.pilot_id
	assert_eq(ShipLaunch.launch(b5, c, galaxy.ids), "")
	assert_true(galaxy.zones.character_by_pilot_id(id).wing_commander, "launched")
	var fighter := galaxy.zones.character_by_pilot_id(id).current_ship
	assert_true(DockingPolicy.bring_aboard(b5, fighter))
	assert_true(galaxy.zones.character_by_pilot_id(id).wing_commander, "docked")


func test_no_client_is_told_who_commands_a_wing() -> void:
	var data := Character.pilot_data("Rhys Calder", ea.faction_id, 0, galaxy.ids.next_pilot(), 0, 3)
	data["wing_commander"] = true
	assert_true(b5.spawn_crew(data).wing_commander)
	assert_false(data.has("wing_commander"), "Godot sends this dictionary to clients as it is now")
