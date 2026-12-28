extends GutTest
## Small craft that fly in to dock get there, whatever their engines (2026-12-23):
## slow turners and craft with weak side jets, or none, used to swing to and fro
## across the approach point for good, or went in off the centre line and jammed
## against the edge of the bay.

const Ticks := preload("res://tests/unit/ticks.gd")
const MAX_TICKS := 60 * 110
const STARTS := 8

var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func test_a_raider_fighter_docks_without_side_jets() -> void:
	await _all_dock(&"b5:raider_fighter")


func test_a_cargo_shuttle_docks_with_weak_side_jets() -> void:
	await _all_dock(&"b5:ea_shuttle_cargo")


## #94: it stopped dead at the approach point, then flew in at half the speed allowed: 47 to 50 s.
func test_a_starfury_docks_without_dawdling() -> void:
	await _all_dock(&"b5:aurora_starfury", 60 * 42)


## Its bays are low and wide: a Starfury rolled 35 degrees or more jammed at the edge (2026-12-27).
func test_a_starfury_docks_at_a_hyperion_however_it_was_rolled() -> void:
	await _all_dock(&"b5:aurora_starfury", 60 * 42, &"b5:hyperion")


## The same jets roll a cargo shuttle and push it sideways: rolling flat out, one slid 100 m
## off the centre line and into the trade station's edge.
func test_a_ship_rolls_level_only_with_jets_to_spare() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	system.add_station(station)
	var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	var way := BayApproach.to(station, station.global_position)
	var inward := (way[1] - way[0]).normalized()
	var rolled := Basis(inward, PI / 2) * Basis.looking_at(inward)
	var docking := BayDocking.new(station, way, HullDetour.new())
	docking.stage = BayDocking.Stage.IN
	ship.place(Transform3D(rolled, way[0]))
	assert_gt(docking.steer(ship)[1].z, 0.5, "on the centre line: it rolls level, the short way round")
	ship.place(Transform3D(rolled, way[0] + inward.cross(Vector3.UP).normalized() * 100.0))
	assert_almost_eq(docking.steer(ship)[1].z, 0.0, 0.01, "off it: its jets push it back first")


func test_a_ship_closing_on_the_centre_line_goes_in_without_stopping() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	system.add_station(station)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	var way := BayApproach.to(station, station.global_position)
	var inward := (way[1] - way[0]).normalized()
	var aside := inward.cross(Vector3.UP).normalized()
	var docking := BayDocking.new(station, way, HullDetour.new())
	ship.place(Transform3D(Basis(), way[0] + aside * 40.0))
	ship.linear_velocity = -aside * 7.0
	assert_true(docking.is_lined_up(ship), "toward the line")
	ship.linear_velocity = -aside * 7.0 + inward * 15.0
	assert_true(docking.is_lined_up(ship), "and on its way in")
	ship.linear_velocity = aside * 7.0
	assert_false(docking.is_lined_up(ship), "away from it")
	ship.linear_velocity = inward * 60.0
	assert_false(docking.is_lined_up(ship), "too fast to go in")
	ship.linear_velocity = Vector3.ZERO
	assert_true(docking.is_lined_up(ship), "at rest beside it")


## STARTS ships of [param craft], each at its own [param host], cleared where they
## waited (AiPilot.hold_off): spread round the approach point, facing anywhere and
## drifting a little. All must be aboard in [param max_ticks].
func _all_dock(craft: StringName, max_ticks := MAX_TICKS, host := &"b5:ea_trade_station") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1  # The same starts every run.
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance", true)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	var flights := []  # Untyped: the ships are freed as they dock.
	for i in STARTS:
		var station: Ship = Content.instantiate(host)
		station.ship_id = galaxy.ids.next_ship()
		station.name = "Station %d" % i
		if station.is_station:
			system.add_station(station)
		else:
			system.add_ship(station)
		station.place(Transform3D(Basis(), Vector3(i * 40000.0, 0, 0)))
		station.faction_id = ea.faction_id
		var ship: Ship = Content.instantiate(craft)
		ship.ship_id = galaxy.ids.next_ship()
		ship.faction_id = ea.faction_id
		system.add_ship(ship)
		var lane := station.deck.request_dock(ship)
		var way := BayApproach.to(station, station.global_position, lane)
		var out := (way[0] - way[1]).normalized()
		var spot := out.cross(Vector3.UP).normalized().rotated(out, TAU * i / STARTS) * AiPilot.HOLD_RING
		var facing := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		ship.place(Transform3D(Basis(facing, rng.randf() * TAU), way[0] + spot))
		ship.linear_velocity = Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 3.0
		var pilot := ship.spawn_crew(Character.pilot_data("Pilot %d" % i, ea.faction_id, 1, galaxy.ids.next_pilot()))
		var seats := ship.find_children("*", "Console", true, false).filter(
				func(c: Node) -> bool: return c.name in [&"Cockpit", &"ConsoleHelm"])
		(seats[0] as Console).occupy(pilot)
		assert_true(pilot.ai_pilot.dock(station, ship.global_position, lane))
		DockStages.lead(pilot)
		flights.append({"ship": ship})
	var flying := func(f: Dictionary) -> bool:
		return is_instance_valid(f.ship) and not f.ship.is_queued_for_deletion()
	var tick := 0
	while tick < max_ticks and flights.any(flying):
		NetworkTime._tick = tick
		await Ticks.run(20, tick, 10)
		tick += 20
	var left := range(STARTS).filter(func(i: int) -> bool: return flying.call(flights[i]))
	assert_eq(left, [], "every one of them docked")


## A knock that sets a craft spinning must not leave it so: a cargo shuttle, with no
## jet that counted for a roll, tumbled for good and never got where it was going (#63).
func test_a_knocked_craft_stops_spinning_and_flies_on() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance", true)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	var flights := []
	for craft: StringName in [&"b5:ea_shuttle_cargo", &"b5:raider_fighter", &"b5:aurora_starfury"]:
		for spin: Vector3 in [Vector3(2, 1, 0), Vector3(0.3, 0.5, 2)]:
			var ship: Ship = Content.instantiate(craft)
			ship.ship_id = galaxy.ids.next_ship()
			ship.faction_id = ea.faction_id
			system.add_ship(ship)
			ship.place(Transform3D(Basis(Vector3.UP, 1.0), Vector3(flights.size() * 20000.0, 0, 0)))
			ship.angular_velocity = spin
			var pilot := ship.spawn_crew(Character.pilot_data("Pilot", ea.faction_id, 1, galaxy.ids.next_pilot()))
			var seats := ship.find_children("*", "Console", true, false).filter(
					func(c: Node) -> bool: return c.name in [&"Cockpit", &"ConsoleHelm"])
			(seats[0] as Console).occupy(pilot)
			pilot.ai_pilot.fly_to(ship.global_position + Vector3(0, 0, 40_000))
			flights.append({"ship": ship, "what": "%s, spin %s" % [craft, spin]})
	# A shuttle takes 36 to 108 s, by which way it happens to face as the spin ends (24
	# random spins, 2026-12-24).
	await Ticks.run(60 * 110, 0, 10)
	for f in flights:
		assert_lt(f.ship.angular_velocity.length(), 0.1, "%s: steady" % f.what)
		assert_gt(f.ship.linear_velocity.z, 240.0, "%s: on its way" % f.what)
