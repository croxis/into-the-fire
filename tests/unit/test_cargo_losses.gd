extends GutTest
## NPC freighters, slice 2 (#63): what happens after a loss. A shuttle lost on
## its way home from another station is bought again by its home (slice 1 left
## that out: the other station kept its space), and a pilot whose shuttle was
## taken at the other station gets home. In the Testbox's own stations.

const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var home: Ship
var other: Ship


func before_each() -> void:
	NetworkTime._tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	home = _station("Ganymede")
	other = _station("Callisto")


func after_each() -> void:
	NetworkTime._tick = 0


func _station(place: String) -> Ship:
	return galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/%s Trade Station" % place) as Ship


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


func _think(id: int) -> bool:
	var pilot := galaxy.zones.character_by_pilot_id(id)
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), pilot).tick() == BT.SUCCESS


## A run whose shuttle has docked at the other station; its pilot's ID.
func _at_the_other_station() -> int:
	var pilot := CargoRun.free_pilot(galaxy, home)
	assert_not_null(CargoRun.assign(galaxy, 0, home, pilot, home, other, &"b5:foodstuffs", 50))
	TakeOrders.claim(pilot, galaxy)
	assert_true(_think(pilot.pilot_id))
	var ship := _launch(pilot.pilot_id)
	assert_true(DockingPolicy.bring_aboard(other, ship))
	ship.free()
	return pilot.pilot_id


func _launch(id: int) -> Ship:
	assert_eq(CrewOrders.launch_for_orders(galaxy.zones.character_by_pilot_id(id), galaxy), "")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	ship.is_spawning = false
	return ship


func test_a_shuttle_lost_on_the_way_home_is_bought_again_by_its_home() -> void:
	var id := _at_the_other_station()
	assert_true(_think(id), "sold")
	var ship := _launch(id)
	ship.health = 0
	assert_eq(_hangar(other).replacements().size(), 0)
	assert_eq(_hangar(home).replacements().size(), 1)
	if _hangar(home).replacements().size() != 1:
		return
	assert_eq(_hangar(home).replacements()[0].content_id, SHUTTLE)
	var fund := (home.get_component(Market) as Market).fund()
	var had := fund.balance
	for minute in 11:
		galaxy.hangar_upkeep.run(_hangar(home), 60.0)
	assert_eq(fund.balance, had - HangarUpkeep.replacement_price(SHUTTLE), "once, by its home")
	assert_eq(_shuttles(home), 6)


func test_its_home_keeps_its_space_even_when_the_other_station_is_gone() -> void:
	var id := _at_the_other_station()
	_think(id)
	var ship := _launch(id)
	assert_true(ship.ship_id in _hangar(home).based_out(), "its own again, once out")
	other.health = 0
	ship.health = 0
	assert_eq(_hangar(home).replacements().size(), 1)


func test_home_with_its_shuttle_it_keeps_no_second_space() -> void:
	var id := _at_the_other_station()
	_think(id)
	var used := _hangar(home).spaces_used()
	var ship := _launch(id)
	assert_eq(_hangar(home).spaces_used(), used + 1)
	assert_true(DockingPolicy.bring_aboard(home, ship))
	ship.free()
	assert_eq(_hangar(home).spaces_used(), used + 1)
	assert_true(_hangar(home).based_out().is_empty())
	assert_true(_hangar(other).based_out().is_empty())


func test_it_waits_while_its_home_cannot_afford_one() -> void:
	var id := _at_the_other_station()
	_think(id)
	_launch(id).health = 0
	var fund := (home.get_component(Market) as Market).fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance, "test")
	for minute in 11:
		galaxy.hangar_upkeep.run(_hangar(home), 60.0)
	assert_eq(_shuttles(home), 5)
	galaxy.state.economy.ledger.mint(fund, HangarUpkeep.replacement_price(SHUTTLE), "test")
	for minute in 11:
		galaxy.hangar_upkeep.run(_hangar(home), 60.0)
	assert_eq(_shuttles(home), 6)


func test_a_pilot_whose_shuttle_was_taken_gets_home() -> void:
	var id := _at_the_other_station()
	for record in _hangar(other).stored().duplicate():
		if record.ownership and record.ownership.home_id == home.ship_id:
			_hangar(other).take(record)
	assert_true(_think(id))
	var pilots := []
	for ship: Ship in [home, other]:
		for c in ship.get_crew():
			if c.pilot_id == id and not c.is_queued_for_deletion():
				pilots.append(ship)
	assert_eq(pilots, [home])
	assert_true(galaxy.state.objectives.claimed_by(id).is_empty())
	assert_eq(galaxy.state.air_groups.carrier_of(id), home.ship_id)


func _shuttles(station: Ship) -> int:
	return _hangar(station).stored().filter(func(r: ObjectRecord) -> bool: return r.content_id == SHUTTLE).size()
