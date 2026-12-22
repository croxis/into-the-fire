extends GutTest
## The record layer (saves slice 2, #37): a world's objects as plain records
## (ObjectRecord), between scenarios and nodes. ScenarioLoader.to_records turns
## a scenario into records with no scene tree; WorldSpawner builds nodes from
## them; SpaceObject.to_record writes a node's state back (before a save).

const SYSTEM := &"t:system"
const SHIP := &"t:ship"

var content: ContentRegistry


func before_each() -> void:
	content = ContentRegistry.new()
	content.register(SYSTEM, &"system", "res://systems/system_template.tscn")
	content.register(SHIP, &"ship", "res://ships/Ship.tscn")
	content.register(&"b5:jump_gate", &"object", Content.path_of(&"b5:jump_gate"))


func _scenario() -> Scenario:
	var s := Scenario.new()
	for n in ["Earth Alliance", "Babylon 5"]:
		var f := ScenarioFaction.new()
		f.name = n
		f.parent = "" if n == "Earth Alliance" else "Earth Alliance"
		s.factions.append(f)
	s.factions[0].ranks = PackedStringArray(["Ensign", "Lieutenant", "Commander"])
	s.systems.assign([SYSTEM])
	return s


func _entry(ship_name: String, faction := "Babylon 5", id := SHIP) -> ScenarioShip:
	var e := ScenarioShip.new()
	e.content_id = id
	e.ship_name = ship_name
	e.system = SYSTEM
	e.faction = faction
	return e


func _crew(crew_name: String, rank := "", wing := "", console := NodePath()) -> ScenarioCrew:
	var c := ScenarioCrew.new()
	c.name = crew_name
	c.rank = rank
	c.wing = wing
	c.console = console
	return c


func test_a_scenario_becomes_records_without_nodes() -> void:
	var s := _scenario()
	var first := _entry("Alpha 1")
	first.position = Vector3(10, 20, 30)
	first.rotation_degrees = Vector3(10, 20, 30)
	first.invulnerable = true
	first.excluded_from_picture = true
	first.loses_game = true
	first.wings = PackedStringArray(["Zeta"])
	first.crew.assign([_crew("Ivanova", "Commander", "Alpha", ^"Consoles/Helm"), _crew("Garibaldi")])
	var gate := _entry("Gate", "", &"b5:jump_gate")
	gate.rails_body = &"jump_gate"
	gate.rails_offset = Vector3(0, 0, 100)
	s.ships.assign([first, gate])
	var registry := ScenarioLoader.build_factions(s)
	var ids := WorldIds.new()

	var records := ScenarioLoader.to_records(s, content, registry, ids)

	assert_eq(records.size(), 2)
	var ship: ObjectRecord = records[0]
	assert_eq(ship.object_id, 1)
	assert_eq(ship.kind, &"ship")
	assert_eq(ship.content_id, SHIP)
	assert_eq(ship.name, "Alpha 1")
	assert_eq(ship.system, SYSTEM)
	assert_eq(ship.faction_id, registry.find_by_name("Babylon 5").faction_id)
	assert_true(ship.invulnerable)
	assert_true(ship.excluded_from_picture)
	assert_true(ship.survives_zero_hull, "loses_game: kept at zero hull")
	assert_eq(ship.wings, PackedStringArray(["Zeta"]))
	assert_almost_eq(ship.motion.position, Vector3(10, 20, 30), Vector3.ONE * 1e-9)
	var turned := Node3D.new()
	turned.rotation_degrees = Vector3(10, 20, 30)  # How the old path placed it.
	assert_true(ship.motion.basis.is_equal_approx(turned.basis), "turned as rotation_degrees turns a node")
	turned.free()
	assert_null(ship.health, "no health record: the scene's full health")
	assert_null(ship.rails)
	assert_eq(ship.crew.size(), 2)
	var ivanova: ObjectRecord.Crew = ship.crew[0]
	assert_eq(ivanova.pilot_id, 1)
	assert_eq(ivanova.name, "Ivanova")
	assert_eq(ivanova.faction_id, ship.faction_id, "the ship's faction")
	assert_eq(ivanova.rank, 2, "Commander, from Earth Alliance's ladder")
	assert_eq(ivanova.wing, "Alpha")
	assert_eq(ivanova.wing_carrier_id, 1, "a scenario's wings are its own ship's air group")
	assert_eq(ivanova.seat, ^"Consoles/Helm")
	assert_eq(ship.crew[1].pilot_id, 2)
	assert_eq(ship.crew[1].rank, 0)
	assert_eq(ship.crew[1].wing_carrier_id, 0, "in no wing")

	var gate_record: ObjectRecord = records[1]
	assert_eq(gate_record.object_id, 2)
	assert_eq(gate_record.kind, &"object")
	assert_eq(gate_record.faction_id, FactionRegistry.NO_FACTION)
	assert_eq(gate_record.rails.body_id, &"jump_gate")
	assert_eq(gate_record.rails.offset, Vector3(0, 0, 100))
	assert_eq(ids.next_ship(), 3, "IDs came from the world's counter")
	assert_eq(ids.next_pilot(), 3)


## Economy slice 7a (#35): a scenario names a ship's captain among its crew.
func test_a_scenario_names_a_ships_captain() -> void:
	var s := _scenario()
	var e := _entry("Alpha 1")
	var garibaldi := _crew("Garibaldi")
	garibaldi.captain = true
	e.crew.assign([_crew("Ivanova", "Commander"), garibaldi])
	var plain := _entry("Alpha 2")
	s.ships.assign([e, plain])
	var records := ScenarioLoader.to_records(s, content, ScenarioLoader.build_factions(s), WorldIds.new())
	var ship: ObjectRecord = records[0]
	assert_eq(ship.ownership.captain_pilot_id, ship.crew[1].pilot_id, "Garibaldi, not the higher rank")
	assert_eq(ship.ownership.owner_faction_id, ship.faction_id)
	assert_null(records[1].ownership, "none named: found when asked")


func test_two_captains_aboard_are_an_error() -> void:
	var s := _scenario()
	var e := _entry("Alpha 1")
	var a := _crew("Ivanova")
	a.captain = true
	var b := _crew("Garibaldi")
	b.captain = true
	e.crew.assign([a, b])
	s.ships.assign([e])
	assert_has(ScenarioLoader.validate(s, content), "ship 'Alpha 1': more than one captain")


func test_a_start_near_a_body_becomes_a_place_and_velocity() -> void:
	# Babylon 5 orbits Epsilon III; a free ship beside it starts moving with it.
	var ephemeris := Ephemeris.new(load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem)
	var s := _scenario()
	var entry := _entry("Alpha 1")
	entry.near_body = &"babylon_5"
	entry.position = Vector3(0, 0, -2000)
	s.ships.assign([entry])
	var tick := 600.0

	var record: ObjectRecord = ScenarioLoader.to_records(s, content, ScenarioLoader.build_factions(s),
			WorldIds.new(), {SYSTEM: ephemeris}, tick)[0]

	var t := System.seconds_at(tick)
	var b5_velocity := ephemeris.velocity_of(&"babylon_5", t)
	assert_gt(b5_velocity.length(), 1000.0, "B5 moves at orbital speed")
	assert_almost_eq(record.motion.position, ephemeris.position_of(&"babylon_5", t) + Vector3(0, 0, -2000),
			Vector3.ONE * 1e-3)
	assert_almost_eq(record.motion.linear_velocity, b5_velocity, Vector3.ONE * 1e-6)


## A Galaxy with two template systems, for building nodes from records.
func _world() -> Dictionary:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var systems := []
	for n in ["Source", "Destination"]:
		var system: System = preload("res://systems/system_template.tscn").instantiate()
		system.name = n
		galaxy.zones.add_system(system)
		systems.append(system)
	content.register(&"b5:aurora_starfury", &"ship", Content.path_of(&"b5:aurora_starfury"))
	return {"galaxy": galaxy, "source": systems[0], "destination": systems[1]}


## A Starfury as a save would hold it: written by hand, so nothing here comes
## from the code under test.
func _starfury(faction_id: int) -> ObjectRecord:
	var r := ObjectRecord.new()
	r.object_id = 7
	r.kind = &"ship"
	r.content_id = &"b5:aurora_starfury"
	r.name = "Alpha 1"
	r.system = SYSTEM
	r.faction_id = faction_id
	r.motion = ObjectRecord.Motion.new()
	r.motion.position = Vector3(100, 0, -500)
	r.motion.basis = Basis(Vector3.UP, PI / 2)
	r.motion.linear_velocity = Vector3(0, 0, -250)
	r.motion.angular_velocity = Vector3(0, 0.5, 0)
	r.health = ObjectRecord.Hull.new()
	r.health.hull = 70
	var pilot := ObjectRecord.Crew.new()
	pilot.pilot_id = 3
	pilot.name = "Keffer"
	pilot.faction_id = faction_id
	pilot.rank = 1
	pilot.on_duty = false
	pilot.wing = "Alpha"
	pilot.wing_carrier_id = 99  # Its carrier, not this fighter.
	pilot.seat = ^"Consoles/Cockpit"
	r.crew.assign([pilot])
	return r


func test_a_record_becomes_a_node() -> void:
	var world := _world()
	var galaxy: Galaxy = world.galaxy
	var b5 := galaxy.factions.create("Babylon 5")

	var ship := WorldSpawner.spawn(_starfury(b5.faction_id), world.source, content, galaxy.factions, 1,
			galaxy.state.air_groups) as Ship

	assert_not_null(ship)
	if ship == null:
		return
	assert_eq(System.find_for(ship), world.source)
	assert_eq(String(ship.name), "Alpha 1")
	assert_eq(ship.ship_id, 7)
	assert_eq(ship.faction_id, b5.faction_id)
	assert_has(b5.owned_ships, ship, "its faction owns it: set once it is in the world")
	assert_almost_eq(ship.global_position, Vector3(100, 0, -500), Vector3.ONE * 1e-6)
	assert_almost_eq(ship.global_basis.z, Vector3(1, 0, 0), Vector3.ONE * 1e-6)
	assert_almost_eq(ship.linear_velocity, Vector3(0, 0, -250), Vector3.ONE * 1e-6)
	assert_almost_eq(ship.angular_velocity, Vector3(0, 0.5, 0), Vector3.ONE * 1e-6)
	assert_eq(ship.health, 70)
	assert_eq(ship.get_crew().size(), 1)
	var pilot: Character = ship.get_crew()[0]
	assert_eq(pilot.pilot_id, 3)
	assert_eq(String(pilot.name), "Keffer")
	assert_eq(pilot.rank, 1)
	assert_false(pilot.on_duty)
	assert_eq(pilot.current_console, ship.get_node("Consoles/Cockpit"), "at its seat")
	assert_has(b5.member_ids, 3, "a member of its faction")
	assert_eq(galaxy.state.air_groups.wing_of(3), "Alpha")
	assert_eq(galaxy.state.air_groups.carrier_of(3), 99, "in its carrier's air group")


func test_a_ship_keeps_its_state_through_a_record() -> void:
	var world := _world()
	var galaxy: Galaxy = world.galaxy
	var b5 := galaxy.factions.create("Babylon 5")
	var ship := WorldSpawner.spawn(_starfury(b5.faction_id), world.source, content, galaxy.factions, 1,
			galaxy.state.air_groups) as Ship
	# Play changes it: damage, a move, a turn, a player aboard.
	ship.health = 42
	ship.system_healths[0].points = 3.0
	ship.place(Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(-2000, 50, 900)))
	ship.linear_velocity = Vector3(10, 20, 30)
	ship.angular_velocity = Vector3(0.1, 0, 0)
	var player: Character = ship.get_node("CrewMultiplayerSpawner").spawn(
			Character.pilot_data("Player", b5.faction_id, 5, galaxy.ids.next_pilot(), 11))

	var saved := ship.to_record(content)

	assert_eq(saved.object_id, 7)
	assert_eq(saved.content_id, &"b5:aurora_starfury", "by content ID, never its path")
	assert_eq(saved.system, SYSTEM)
	assert_eq(saved.health.hull, 42)
	assert_almost_eq(saved.health.system_points[0], 3.0, 1e-6)
	assert_almost_eq(saved.motion.position, Vector3(-2000, 50, 900), Vector3.ONE * 1e-6)
	assert_eq(saved.crew.size(), 1, "players come back through their logins, not the ship")
	assert_eq(saved.crew[0].seat, ^"Consoles/Cockpit")
	assert_eq(saved.crew[0].wing_carrier_id, 99)
	player.free()
	ship.leave()

	var loaded := WorldSpawner.spawn(saved, world.destination, content, galaxy.factions, 1,
			galaxy.state.air_groups) as Ship
	_assert_same(loaded.to_record(content), saved)


## Every field of two records agrees (the system aside: both template systems
## share one content ID here).
func _assert_same(got: ObjectRecord, want: ObjectRecord) -> void:
	for field in ["object_id", "kind", "content_id", "name", "faction_id", "invulnerable",
			"survives_zero_hull", "excluded_from_picture", "wings"]:
		assert_eq(got.get(field), want.get(field), field)
	assert_almost_eq(got.motion.position, want.motion.position, Vector3.ONE * 1e-6, "position")
	assert_true(got.motion.basis.is_equal_approx(want.motion.basis), "turn")
	assert_almost_eq(got.motion.linear_velocity, want.motion.linear_velocity, Vector3.ONE * 1e-6)
	assert_almost_eq(got.motion.angular_velocity, want.motion.angular_velocity, Vector3.ONE * 1e-6)
	assert_eq(got.health.hull, want.health.hull, "hull")
	assert_eq(got.health.system_points, want.health.system_points, "system points")
	assert_eq(got.crew.size(), want.crew.size(), "crew")
	for i in mini(got.crew.size(), want.crew.size()):
		for field in ["pilot_id", "name", "faction_id", "rank", "on_duty", "wing", "wing_carrier_id", "seat"]:
			assert_eq(got.crew[i].get(field), want.crew[i].get(field), "crew %d %s" % [i, field])


func test_every_scenario_builds_and_captures_one_record_per_entry() -> void:
	# All four scenarios go through records; capturing the built world gives
	# their entries back, and nothing the game made itself (nav beacons in
	# hyperspace: NavBeacons remakes them from the systems).
	var scenario_ids := Content.registry.ids(&"scenario")
	assert_gte(scenario_ids.size(), 4)
	for id in scenario_ids:
		var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
		galaxy.scenario_id = id
		add_child(galaxy)
		assert_true(galaxy.start_new_world(), "%s builds" % id)
		var scenario := load(Content.path_of(id)) as Scenario
		var records := WorldSpawner.capture(galaxy)
		# Ships kept in hangars are their scenes' stock, not entries (hangars #45).
		assert_false(records.any(func(r: ObjectRecord) -> bool: return r.object_id == 0), "%s: all numbered" % id)
		records.assign(records.filter(func(r: ObjectRecord) -> bool: return r.stowed == null))
		records.sort_custom(func(a: ObjectRecord, b: ObjectRecord) -> bool: return a.object_id < b.object_id)
		assert_eq(records.size(), scenario.ships.size(), "%s: one record per entry" % id)
		for i in mini(records.size(), scenario.ships.size()):
			var entry := scenario.ships[i]
			var r := records[i]
			var label := "%s entry %d" % [id, i]
			assert_eq(r.content_id, entry.content_id, label)
			assert_eq(r.system, entry.system, label)
			if entry.ship_name:
				assert_eq(r.name, entry.ship_name, label)
			var faction := galaxy.factions.find_by_name(entry.faction)
			assert_eq(r.faction_id, faction.faction_id if faction else FactionRegistry.NO_FACTION, label)
			assert_eq(r.crew.size(), entry.crew.size(), label + " crew")
		remove_child(galaxy)
		galaxy.free()


func test_a_gate_keeps_its_rails_and_drive_through_a_record() -> void:
	var world := _world()
	var galaxy: Galaxy = world.galaxy
	var r := ObjectRecord.new()
	r.object_id = 12
	r.kind = &"object"
	r.content_id = &"b5:jump_gate"
	r.name = "Gate"
	r.system = SYSTEM
	r.motion = ObjectRecord.Motion.new()
	r.motion.basis = Basis(Vector3.UP, PI)
	r.jump_drive = ObjectRecord.Drive.new()
	r.jump_drive.target = TimedEffect.Target.OPEN
	r.jump_drive.since_tick = 1200
	r.jump_drive.direction = JumpVortex.Direction.EXIT
	var gate := WorldSpawner.spawn(r, world.source, content, galaxy.factions, 1)
	var drive := gate.get_component(JumpDrive) as JumpDrive
	assert_eq(drive.target, TimedEffect.Target.OPEN)
	assert_eq(drive.since_tick, 1200)
	assert_eq(drive.direction(), JumpVortex.Direction.EXIT)

	var saved := gate.to_record(content)
	assert_eq(saved.kind, &"object")
	assert_eq(saved.jump_drive.since_tick, 1200)
	assert_eq(saved.jump_drive.direction, JumpVortex.Direction.EXIT)
	assert_true(saved.motion.basis.is_equal_approx(Basis(Vector3.UP, PI)))
	assert_null(saved.rails, "not on rails: none written")
	assert_eq(saved.crew.size(), 0)


func test_rails_go_onto_the_node_and_back() -> void:
	# In Ran, whose bodies include the gate's own (jump_gate, beside Babylon 5).
	var world := _world()
	var galaxy: Galaxy = world.galaxy
	var ran: System = Content.instantiate(&"b5:ran")
	galaxy.zones.add_system(ran)
	content.register(&"b5:ran", &"system", Content.path_of(&"b5:ran"))
	var r := ObjectRecord.new()
	r.object_id = 13
	r.kind = &"object"
	r.content_id = &"b5:jump_gate"
	r.system = &"b5:ran"
	r.rails = ObjectRecord.Rails.new()
	r.rails.body_id = &"jump_gate"
	r.rails.offset = Vector3(0, 0, 250)
	var gate := WorldSpawner.spawn(r, ran, content, galaxy.factions, 1)
	var rails := gate.get_component(OrbitRails) as OrbitRails
	assert_true(rails.is_active(), "riding its body")
	assert_eq(rails.offset, Vector3(0, 0, 250))
	var saved := gate.to_record(content)
	assert_eq(saved.system, &"b5:ran", "its system by content ID")
	assert_eq(saved.rails.body_id, &"jump_gate")
	assert_eq(saved.rails.offset, Vector3(0, 0, 250))
