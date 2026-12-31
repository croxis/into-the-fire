extends GutTest
## Patrols by where a base is (owner, 2026-12-30): doctrine sets how many fighters a
## station's or a capital ship's commander keeps out, by whether its side's top faction
## claims the system, whether a jump gate or nav beacon is within 200 km, and whether
## hostiles are remembered in the system.

const GATE_M := 200_000.0

var galaxy: Galaxy
var system: System
var ea: Faction
var b5: Faction
var narn: Faction
var station: Ship
var board: ObjectiveBoard


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	narn = galaxy.factions.create("Narn Regime")
	b5.doctrine = _doctrine()
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	station = _ship(&"b5:ea_trade_station", b5)
	board = galaxy.state.objectives


func _ship(id: StringName, faction: Faction) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	return ship


func _gate(metres: float) -> SpaceObject:
	var gate: SpaceObject = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	system.add_object(gate)
	gate.position = Vector3(0, 0, metres)
	return gate


func _sizes(base: int) -> PatrolDoctrine:
	var p := PatrolDoctrine.new()
	p.own_system_by_gate = base + 1
	p.own_system_remote = base
	p.neutral_system_by_gate = base + 2
	p.neutral_system_remote = base + 3
	p.under_threat = base + 6
	return p


## Stations: 1 by a gate and 0 far off at home, 2 and 3 elsewhere, 6 under threat.
## Capital ships: 10 more of each, to tell them apart.
func _doctrine() -> FactionDoctrine:
	var d := FactionDoctrine.new()
	d.station_patrols = _sizes(0)
	d.capital_ship_patrols = _sizes(10)
	return d


func _wanted(ship: Ship, threat := 0.0) -> int:
	return CommanderPatrol.wanted_fighters(ship.faction.get_doctrine(), ship, threat)


func _remember_hostile(in_system: String) -> void:
	b5.contact_memory[999] = {"seen": 0.0, "body": &"", "position": Vector3.ZERO, "system": in_system}


# How many ----------------------------------------------------------------------

func test_by_a_gate_in_its_own_sides_system() -> void:
	_gate(50_000.0)
	system.claimed_by_id = ea.faction_id
	assert_eq(_wanted(station), 1, "claimed by its top faction")
	system.claimed_by_id = b5.faction_id
	assert_eq(_wanted(station), 1, "or by one of its side's others")


func test_far_from_any_gate_in_its_own_sides_system() -> void:
	system.claimed_by_id = ea.faction_id
	assert_eq(_wanted(station), 0, "no gate at all")
	_gate(GATE_M + 1000.0)
	assert_eq(_wanted(station), 0, "a gate too far off")


func test_neutral_space_is_what_its_side_does_not_claim() -> void:
	assert_eq(_wanted(station), 3, "nobody's, no gate")
	_gate(50_000.0)
	assert_eq(_wanted(station), 2, "nobody's, by a gate")
	system.claimed_by_id = narn.faction_id
	assert_eq(_wanted(station), 2, "somebody else's")


func test_near_is_within_200_km_and_doctrine_can_say_otherwise() -> void:
	var gate := _gate(GATE_M - 1000.0)
	system.claimed_by_id = ea.faction_id
	assert_eq(_wanted(station), 1)
	b5.doctrine.near_gate_distance = 100_000.0
	assert_eq(_wanted(station), 0)
	b5.doctrine.near_gate_distance = GATE_M
	gate.queue_free()
	assert_eq(_wanted(station), 0, "a gate that is going is none")


func test_a_nav_beacon_counts_as_a_gate() -> void:
	system.claimed_by_id = ea.faction_id
	var beacon: SpaceObject = Content.instantiate(&"b5:nav_beacon")
	beacon.ship_id = galaxy.ids.next_ship()
	system.add_object(beacon)
	beacon.position = Vector3(50_000, 0, 0)
	assert_eq(_wanted(station), 1)


func test_hostiles_in_its_system_call_for_the_patrol_under_threat() -> void:
	system.claimed_by_id = ea.faction_id
	_remember_hostile("epsilon")
	assert_eq(_wanted(station), 6)
	b5.contact_memory.clear()
	_remember_hostile("elsewhere")
	assert_eq(_wanted(station), 0, "another system's are no threat here")
	b5.system_threats["epsilon"] = {999: {"seen": 0.0, "local": Vector3.ZERO}}
	assert_eq(_wanted(station), 6, "remembered for longer than a contact's ghost")


func test_a_threat_never_makes_the_patrol_smaller() -> void:
	b5.doctrine.station_patrols.under_threat = 0
	_gate(50_000.0)
	_remember_hostile("epsilon")
	assert_eq(_wanted(station), 2)


func test_more_for_each_unit_of_threat_on_top() -> void:
	b5.doctrine.fighters_per_threat = 2
	_remember_hostile("epsilon")
	assert_eq(_wanted(station, 1.5), 9)


func test_capital_ships_have_their_own_numbers() -> void:
	var hyperion := _ship(&"b5:hyperion", b5)
	system.claimed_by_id = ea.faction_id
	assert_eq(_wanted(hyperion), 10)
	_gate(50_000.0)
	assert_eq(_wanted(hyperion), 11)
	b5.doctrine.capital_ship_patrols = null
	assert_eq(_wanted(hyperion), 0, "none set: no patrols")
	assert_eq(_wanted(station), 1, "its stations' stay")


func test_none_without_a_doctrine() -> void:
	assert_eq(CommanderPatrol.wanted_fighters(null, station, 5.0), 0)
	assert_eq(CommanderPatrol.wanted_fighters(FactionDoctrine.new(), station, 0.0), 0)


# What the commander posts ------------------------------------------------------

## Runs the command tree's patrol tasks once for a commander aboard [param ship].
func _command(ship: Ship) -> void:
	var commander := ship.spawn_crew(Character.pilot_data("Commander", ship.faction_id, 0, galaxy.ids.next_pilot()))
	var blackboard := Blackboard.new()
	blackboard.set_var(&"threat", 0.0)
	for path: String in ["evaluate_patrol_need", "post_patrol_objective", "post_hyperspace_patrol"]:
		var task: BTTask = load("res://ai/tasks/command/%s.gd" % path).new()
		task.initialize(commander, blackboard, commander)
		assert_eq(task.execute(0.0), BTTask.SUCCESS, path)


func test_players_are_offered_a_patrol_even_where_npcs_fly_none() -> void:
	system.claimed_by_id = ea.faction_id
	_command(station)
	assert_not_null(CommanderPatrol.player_posting_of(board, station))
	assert_eq(board.all().size(), 1, "and nothing is posted for NPCs")


func test_a_faction_without_patrols_offers_none() -> void:
	b5.doctrine.station_patrols = null
	_command(station)
	assert_eq(board.all().size(), 0)


## A hyperspace with a beam from this system's beacon to another's.
func _hyperspace() -> void:
	b5.ranks = PackedStringArray(["Crewman", "Petty Officer"])
	b5.merit_rules = MeritRules.new()
	b5.merit_rules.hyperspace_patrol_rank = "Petty Officer"
	b5.doctrine.hyperspace_patrol = 2
	system.hyperspace_point = Vector3.ZERO
	var other: System = preload("res://systems/system_template.tscn").instantiate()
	other.name = "other"
	other.hyperspace_point = Vector3(300_000, 0, 0)
	galaxy.zones.add_system(other)
	var gate: SpaceObject = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	other.add_object(gate)
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))
	NavBeacons.place_all(galaxy)


func _hyperspace_postings() -> int:
	return board.all().filter(func(o: Objective) -> bool:
			return o.type == Objective.Type.HYPERSPACE_PATROL and not o.is_closed()).size()


func test_hyperspace_patrols_are_only_for_bases_by_a_gate() -> void:
	var gate := _gate(50_000.0)
	_hyperspace()
	_command(station)
	assert_eq(_hyperspace_postings(), 2, "one for NPCs, one for players")
	gate.position = Vector3(0, 0, GATE_M + 1000.0)
	_command(station)
	assert_null(HyperspacePatrol.player_posting_of(board, station), "one from before is taken down")


# The Earth Alliance's -----------------------------------------------------------

func test_the_earth_alliances_peacetime_patrols() -> void:
	# Owner, 2026-12-30: none far from a gate, 1 by one in a system of ours, 2 by one in
	# neutral space. Three once hostiles are about, as before.
	var expected := {
		&"b5:sandbox": {"Babylon 5": 2, "Io Trade Station": 1, "EASS Hyperion": 1, "Europa Trade Station": 0,
				"Ganymede Trade Station": 0, "Callisto Trade Station": 0,
				"Proxima Station": 0},  # 300 km from its gate.
		&"b5:testbox": {"Babylon 5": 2, "Io Trade Station": 1},
	}
	for id: StringName in expected:
		var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
		world.scenario_id = id
		add_child(world)
		assert_true(world.start_new_world())
		var found := 0
		for zone in world.zones.systems():
			for ship in zone.get_ships():
				if expected[id].has(String(ship.name)):
					found += 1
					assert_eq(_wanted(ship), expected[id][String(ship.name)], "%s: %s" % [id, ship.name])
					ship.faction.contact_memory[999] = {"seen": 0.0, "body": &"", "position": Vector3.ZERO,
							"system": String(zone.name)}
					assert_eq(_wanted(ship), 3, "%s: %s under threat" % [id, ship.name])
					ship.faction.contact_memory.clear()
		assert_eq(found, expected[id].size(), id)
		remove_child(world)
		world.free()


func test_a_worlds_doctrine_is_a_copy_all_the_way_down() -> void:
	var s := Scenario.new()
	var f := ScenarioFaction.new()
	f.name = "Earth Alliance"
	f.doctrine = _doctrine()
	s.factions = [f]
	var made := ScenarioLoader.build_factions(s).find_by_name("Earth Alliance").doctrine
	made.station_patrols.under_threat = 99
	assert_eq(f.doctrine.station_patrols.under_threat, 6)


func test_a_claim_names_a_system_and_a_faction_of_the_scenario() -> void:
	var s := (load(Content.path_of(&"b5:sandbox")) as Scenario).duplicate() as Scenario
	assert_eq(ScenarioLoader.validate(s, Content.registry).size(), 0)
	s.claimed_systems = {&"b5:sol_system": "Nobody", &"b5:nowhere": "Earth Alliance"}
	assert_eq(ScenarioLoader.validate(s, Content.registry).size(), 2)
