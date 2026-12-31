extends GutTest
## Ranks (consoles slice 1): each faction has a ladder of named ranks, lowest
## first, and child factions use their parent's; a character's rank is an index into
## its faction's ladder. It travels with the character (spawn data, launch,
## respawn) and to clients with the factions. Scenarios name ranks.

var galaxy: Galaxy
var ea: Faction
var b5: Faction
var aircrew: Faction

const LADDER := ["Crewman", "Ensign", "Lieutenant", "Commander", "Captain"]


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(LADDER)
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)


func test_child_factions_use_the_nearest_ladder_above() -> void:
	assert_eq(aircrew.get_ranks(), PackedStringArray(LADDER))
	assert_eq(aircrew.rank_name(2), "Lieutenant")
	assert_eq(aircrew.rank_name(9), "", "off the ladder")
	b5.ranks = PackedStringArray(["Tech", "Chief"])
	assert_eq(aircrew.rank_name(1), "Chief", "the nearest ladder wins")
	var narn := galaxy.factions.create("Narn Regime")
	assert_eq(narn.get_ranks(), PackedStringArray(), "no ladder anywhere above")


func test_ladders_reach_clients() -> void:
	var copy := FactionRegistry.from_data(galaxy.factions.to_data())
	assert_eq(copy.find_by_name("Aircrew").rank_name(3), "Commander")


func test_a_pilot_keeps_its_rank_when_it_launches() -> void:
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = b5.faction_id
	var pilot := carrier.spawn_crew(Character.pilot_data("Zeta 1", aircrew.faction_id, 0,
			galaxy.ids.next_pilot(), 0, 2))
	assert_eq(pilot.rank, 2)
	assert_eq(pilot.rank_name(), "Lieutenant")
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	assert_eq(fighter.get_crew()[0].rank, 2, "the same rank in the fighter")


func test_rank_is_replicated_to_clients() -> void:
	var character: Character = preload("res://characters/character.tscn").instantiate()
	autofree(character)
	var sync := character.get_node("CharacterSync") as MultiplayerSynchronizer
	assert_true(sync.replication_config.has_property(^".:shown_rank"), "their rank, or their cover's")
	assert_true(sync.replication_config.property_get_spawn(^".:shown_rank"))
	assert_false(sync.replication_config.has_property(^".:rank"), "the real one would give a cover away")


# Scenarios ----------------------------------------------------------------------

func _scenario() -> Scenario:
	var s := Scenario.new()
	var top := ScenarioFaction.new()
	top.name = "Earth Alliance"
	top.ranks = PackedStringArray(LADDER)
	var aircrew := ScenarioFaction.new()
	aircrew.name = "Aircrew"
	aircrew.parent = "Earth Alliance"
	s.factions.assign([top, aircrew])
	return s


func test_scenarios_load_ladders_and_name_crew_ranks() -> void:
	var s := _scenario()
	var registry := ScenarioLoader.build_factions(s)
	assert_eq(registry.find_by_name("Earth Alliance").get_ranks(), PackedStringArray(LADDER))
	var content := ContentRegistry.new()
	var ship := ScenarioShip.new()
	ship.content_id = &"b5:hyperion"
	ship.faction = "Earth Alliance"
	var crew := ScenarioCrew.new()
	crew.name = "Ivanova"
	crew.faction = "Aircrew"
	crew.rank = "Commander"  # From the ladder above its faction.
	ship.crew.assign([crew])
	s.ships.assign([ship])
	var errors := ScenarioLoader.validate(s, content)
	assert_false(Array(errors).any(func(e: String) -> bool: return e.contains("rank")), "a known rank")
	crew.rank = "Grand Admiral"
	errors = ScenarioLoader.validate(s, content)
	assert_true(Array(errors).any(func(e: String) -> bool: return e.contains("rank 'Grand Admiral'")))


func test_the_sandbox_crew_have_ranks() -> void:
	var content := ContentRegistry.new()
	content.load_manifest("res://content/babylon5.cfg")
	var sandbox := load(content.path_of(&"b5:sandbox")) as Scenario
	assert_eq(ScenarioLoader.validate(sandbox, content), PackedStringArray())
	var registry := ScenarioLoader.build_factions(sandbox)
	assert_eq(registry.find_by_name("Babylon 5").rank_name(0), "Crewman", "players start here")
	var commander: ScenarioCrew = sandbox.ships[0].crew[0]
	assert_eq(commander.rank, "Commander")
