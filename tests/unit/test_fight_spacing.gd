extends GutTest
## NPC pilots keep apart while they fight (GunFight): those after one ship all went to the
## same place, 10 to 80 m from each other, and shot each other there (found 2026-12-31).

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var enemy: Ship
var _fighting: Dictionary[Ship, Character] = {}


func before_each() -> void:
	galaxy = Build.galaxy(self)
	system = Build.system(galaxy, "Here")
	ea = galaxy.factions.create("Earth Alliance")
	_fighting.clear()
	enemy = Build.ship(galaxy, system, &"b5:raider_fighter", ea, Vector3(0, 0, -GunFight.STANDOFF))
	enemy.max_health = 1000000
	enemy.health = 1000000


func _fighter(at: Vector3) -> Ship:
	var fury := Build.starfury(galaxy, system, ea, at)
	var pilot := Build.npc(galaxy, fury, "Pilot %d" % _fighting.size())
	if pilot.current_console == null:
		ShipLaunch.helm_console(fury).occupy(pilot)
	_fighting[fury] = pilot
	return fury


func _fight(seconds: float) -> void:
	for i in int(seconds * 15):
		for fury in _fighting:
			if not _fighting[fury].ai_pilot.is_engaging():
				_fighting[fury].ai_pilot.engage(enemy)  # No hostile to its own thinking: it would break off.
		await Ticks.run(4, 2 + i * 4, 4)


func test_two_side_by_side_move_apart() -> void:
	var one := _fighter(Vector3(-15, 0, 0))
	var two := _fighter(Vector3(15, 0, 0))
	await _fight(15.0)
	assert_gt(one.global_position.distance_to(two.global_position), 90.0)
	for fury: Ship in [one, two]:
		assert_almost_eq(fury.global_position.distance_to(enemy.global_position), GunFight.STANDOFF, 80.0, "still at its range")


func test_one_behind_the_other_gets_a_line_of_its_own() -> void:
	_fighter(Vector3(0, 0, 0))
	_fighter(Vector3(0, 0, 60))  # Straight behind: its friend is in its line of fire.
	await _fight(15.0)
	for fury in _fighting:
		assert_true(_fighting[fury].ai_pilot.wants_fire(), "%s may fire" % _fighting[fury].name)


func test_one_alone_is_not_pushed() -> void:
	var fury := _fighter(Vector3.ZERO)
	await _fight(5.0)
	assert_lt(Vector2(fury.global_position.x, fury.global_position.y).length(), 5.0)


func test_a_big_ship_beside_it_does_not_push() -> void:
	# Stations and capitals are flown round (HullDetour); this is for fighters.
	var fury := _fighter(Vector3.ZERO)
	var big := Build.ship(galaxy, system, &"b5:hyperion", ea, Vector3(900, 0, 0))
	assert_true(big.is_capital)
	await _fight(5.0)
	assert_lt(Vector2(fury.global_position.x, fury.global_position.y).length(), 5.0)
