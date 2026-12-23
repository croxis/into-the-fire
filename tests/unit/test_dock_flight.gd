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


## STARTS ships of [param craft], each at its own trade station, cleared where they
## waited (AiPilot.hold_off): spread round the approach point, facing anywhere and
## drifting a little. All must be aboard in MAX_TICKS.
func _all_dock(craft: StringName) -> void:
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
		var station: Ship = Content.instantiate(&"b5:ea_trade_station")
		station.ship_id = galaxy.ids.next_ship()
		station.name = "Station %d" % i
		system.add_station(station)
		station.place(Transform3D(Basis(), Vector3(i * 40000.0, 0, 0)))
		station.faction_id = ea.faction_id
		var ship: Ship = Content.instantiate(craft)
		ship.ship_id = galaxy.ids.next_ship()
		ship.faction_id = ea.faction_id
		system.add_ship(ship)
		var lane := station.deck.request_dock(ship)
		var way := AiPilot.approach_to(station, station.global_position, lane)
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
		flights.append({"ship": ship, "pilot": pilot, "station": station, "going_in": false})
	var flying := func(f: Dictionary) -> bool:
		return is_instance_valid(f.ship) and not f.ship.is_queued_for_deletion()
	var tick := 0
	while tick < MAX_TICKS and flights.any(flying):
		NetworkTime._tick = tick
		await Ticks.run(20, tick, 10)
		tick += 20
		for f: Dictionary in flights:
			if not f.going_in and flying.call(f) and f.pilot.ai_pilot.is_going_in():
				f.going_in = true
				f.station.deck.request_dock(f.ship)  # As DockIn does, once.
	var left := range(STARTS).filter(func(i: int) -> bool: return flying.call(flights[i]))
	assert_eq(left, [], "every one of them docked")
