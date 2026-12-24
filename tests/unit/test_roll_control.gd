extends GutTest
## A ship that can be knocked must be able to stop any spin. `Engines` counts a
## jet for a turn only when 0.4 of its torque is about that axis; a ship whose jets
## all miss that for roll tumbles for good (the cargo shuttle, #63; the medium
## freighter, 2026-12-23). The Hyperion has no roll jets, but nothing can knock it.

const Ticks := preload("res://tests/unit/ticks.gd")
const KNOCKABLE: Array[StringName] = [&"b5:aurora_starfury", &"b5:raider_fighter",
		&"b5:ea_shuttle_cargo", &"b5:ea_freighter_medium", &"b5:raider_carrier"]

var galaxy: Galaxy
var ea: Faction
var system: System
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func test_every_ship_that_can_be_knocked_turns_both_ways_about_every_axis() -> void:
	for craft in KNOCKABLE:
		var engines := _add(craft, Vector3.ZERO).get_node("Engines")
		for axis in 3:
			for way: float in [1.0, -1.0]:
				assert_gt(engines.max_torque_about(axis, way), 0.0,
						"%s: %s, way %d" % [craft, ["pitch", "yaw", "roll"][axis], way])


## Slower spins than test_dock_flight's: a knock turns 150,000 t or more slowly.
func test_a_knocked_big_ship_stops_spinning() -> void:
	var ships: Array[Ship] = []
	for craft: StringName in [&"b5:ea_freighter_medium", &"b5:raider_carrier"]:
		var ship := _add(craft, Vector3(ships.size() * 20000.0, 0, 0))
		ship.angular_velocity = Vector3(0.02, 0.01, 0.05)
		for console: Console in ship.find_children("*", "Console", true, false):
			var helm := console.get_capability(HelmCapability) as HelmCapability
			if helm:
				var pilot := ship.spawn_crew(Character.pilot_data("Pilot", ea.faction_id, 5, galaxy.ids.next_pilot()))
				console.occupy(pilot)
				helm.autospin = true
				break
		ships.append(ship)
	await Ticks.run(60 * 60, 0, 10)
	for ship in ships:
		assert_lt(ship.angular_velocity.length(), 0.005, "%s: steady" % ship.ship_class)


## Why it needs no roll jets: its hull is moved with it, not pushed (CarriedHull).
func test_a_ram_does_not_move_a_hyperion() -> void:
	var hyperion := _add(&"b5:hyperion", Vector3.ZERO)
	var fighter := _add(&"b5:aurora_starfury", Vector3(20, 400, 0))
	fighter.linear_velocity = Vector3(0, -200, 0)
	await Ticks.run(240)
	assert_ne(fighter.linear_velocity, Vector3(0, -200, 0), "it hit")
	assert_eq(hyperion.angular_velocity, Vector3.ZERO)
	assert_eq(hyperion.linear_velocity, Vector3.ZERO)


func _add(craft: StringName, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(craft)
	ship.ship_id = galaxy.ids.next_ship()
	ship.faction_id = ea.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	return ship
