extends GutTest
## Escorts, step 1 (#67): an ESCORT order goes on after a save and a restart, each
## pilot in its own place. The Testbox's own Ganymede station, pilots and ships.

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


func _world() -> Galaxy:
	var galaxy := _galaxy()
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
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


func _station(galaxy: Galaxy, place: String) -> Ship:
	return galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/%s Trade Station" % place) as Ship


func test_an_escort_goes_on_after_a_restart() -> void:
	var galaxy := _world()
	var home := _station(galaxy, "Ganymede")
	var pilots: Array[Character] = []
	for c in home.get_crew():
		if c.wing_carrier_id == home.ship_id:
			pilots.append(c)
	assert_gt(pilots.size(), 2)
	assert_eq(ShipLaunch.launch(home, pilots[0], galaxy.ids), "")
	var charge := galaxy.zones.character_by_pilot_id(pilots[0].pilot_id).current_ship
	var order := EscortDuty.post(galaxy, 0, home, charge, [pilots[1], pilots[2]] as Array[Character])
	var ids := order.claims.duplicate()
	var back := _restart(galaxy, 600)
	var kept := EscortDuty.order_for(back, order.params.charge_id)
	assert_not_null(kept)
	assert_eq(kept.claims, ids)
	assert_eq(EscortDuty.place_of(kept, ids[1]), 1)
	assert_not_null(EscortDuty.charge_of(back, kept))
	assert_false(EscortDuty.is_over(back, kept))


func test_an_escort_whose_charge_is_in_another_system_goes_on_after_a_restart() -> void:
	var galaxy := _world()
	var home := _station(galaxy, "Ganymede")
	var pilots := home.get_crew().filter(func(c: Character) -> bool: return c.wing_carrier_id == home.ship_id)
	assert_eq(ShipLaunch.launch(home, pilots[0], galaxy.ids), "")
	var charge := galaxy.zones.character_by_pilot_id(pilots[0].pilot_id).current_ship
	charge.is_spawning = false
	var order := EscortDuty.post(galaxy, 0, home, charge, [pilots[1]] as Array[Character])
	var elsewhere: System = galaxy.zones.systems().filter(func(s: System) -> bool:
			return s != System.find_for(home) and s != galaxy.zones.hyperspace())[0]
	ZoneTransfer.move(charge, elsewhere, Transform3D(Basis(), Vector3(0, 0, 30_000)), Vector3.ZERO, Vector3.ZERO)
	charge.free()
	var there := String(elsewhere.name)
	var back := _restart(galaxy, 600)
	var kept := EscortDuty.order_for(back, order.params.charge_id)
	assert_not_null(kept)
	assert_false(EscortDuty.is_over(back, kept))
	assert_eq(EscortDuty.system_to_reach(back, kept, _station(back, "Ganymede")).name, there)
