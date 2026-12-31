extends GutTest
## A raid under way goes on after a save and a restart (#74): the Sandbox's own Raider
## carrier, pilots and fighters.

var store: SaveStore
var galaxies: Array[Galaxy] = []


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	for galaxy in galaxies:
		if is_instance_valid(galaxy):
			galaxy.saver.store = null  # Not saved again as it is freed, after the store closes.
	galaxies.clear()
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxies.append(galaxy)
	return galaxy


## Saves [param galaxy], stops it, and boots the save.
func _restart(galaxy: Galaxy, tick: int) -> Galaxy:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()
	var back := _galaxy()
	assert_true(back.continue_world(WorldSave.load_from(store)))
	back.saver.store = store
	return back


func _side(galaxy: Galaxy) -> Faction:
	for ship in galaxy.zones.hyperspace().get_ships():
		if ship.is_capital and ship.faction and ship.faction.get_doctrine() and ship.faction.get_doctrine().raid_fighters > 0:
			return ship.faction
	return null


func _carrier(galaxy: Galaxy) -> Ship:
	var side := _side(galaxy)
	for ship in galaxy.zones.hyperspace().get_ships():
		if ship.is_capital and ship.faction == side:
			return ship
	return null


func test_a_raid_under_way_goes_on_after_a_restart() -> void:
	var galaxy := _galaxy()
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	var carrier := _carrier(galaxy)
	assert_not_null(carrier)
	var side := carrier.faction
	assert_eq(side.get_doctrine().raid_fighters, 3)
	var free := CommanderRaid.free_pilots(galaxy, carrier)
	assert_eq(free.size(), 8, "the Sandbox's Raider pilots, four of them for wings (#113)")
	var route := CommanderRaid.route_for(galaxy, carrier)
	assert_false(route.is_empty(), "its carrier is near enough to the beam's end")

	var prey: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	prey.ship_id = galaxy.ids.next_ship()
	prey.name = "Prey"
	galaxy.zones.hyperspace().add_ship(prey)
	prey.place(Transform3D(Basis(), route.beacon + route.out * 60_000.0))
	prey.faction_id = galaxy.factions.all().filter(func(f: Faction) -> bool:
			return f.resource_name == "Earth Alliance")[0].faction_id
	var raid := CommanderRaid._post_raid(galaxy, 0, carrier, route, prey, free.slice(0, 3))
	var clock := CommanderRaid.clock_of(galaxy, side, side.get_doctrine())
	clock.next_tick = 90_000
	clock.made = 2
	var prey_id := prey.ship_id
	var pilots := raid.claims.duplicate()
	assert_eq(ShipLaunch.launch(carrier, free[0], galaxy.ids), "")
	prey.health = 100

	var back := _restart(galaxy, 600)
	side = _side(back)
	var kept := CommanderRaid.order_of(back, side, Objective.Type.RAID)
	assert_not_null(kept)
	assert_eq(kept.claims, pilots)
	assert_eq(kept.params.prey_id, prey_id)
	assert_eq(RaidDuty.first_of(back, kept), pilots[0], "the one out flying")
	assert_not_null(RaidDuty.home_of(back, kept))
	assert_eq(kept.params.beacon, route.beacon)
	assert_false(RaidDuty.is_over(back, kept), RaidDuty.why_over(back, kept))
	var after := CommanderRaid.clock_of(back, side, side.get_doctrine())
	assert_eq(after.made, 2)
	assert_almost_eq(after.next_tick - NetworkTime.tick, 90_000 - 600, 60, "no raid sooner for the restart")
