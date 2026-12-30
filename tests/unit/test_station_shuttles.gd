extends GutTest
## Trade stations' hangars (owner, 2026-12-21): every EA trade station has a
## 20-space hangar; each Jovian station starts with six cargo shuttles in it
## (three it keeps, three for sale: owner 2026-12-22, #35) and three pilots
## aboard to fly them (the commander will send them to buy and sell for the
## station, a later slice); Io's starts with its five
## Starfuries and six shuttles, and keeps the two of Interplanetary Expeditions,
## the trading company based there (owner, 2026-12-25). A scenario stocks a hangar (ScenarioShip.hangar_stock) once: a
## continued world has what it saved.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const SIX := [SHUTTLE, SHUTTLE, SHUTTLE, SHUTTLE, SHUTTLE, SHUTTLE]
const JOVIAN := ["Europa Trade Station", "Ganymede Trade Station", "Callisto Trade Station"]

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0


func _world(scenario_id: StringName) -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = scenario_id
	assert_true(galaxy.start_new_world())
	return galaxy


func _station(galaxy: Galaxy, station_name: String) -> Ship:
	return galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/" + station_name)


func _kept(station: Ship) -> Array:
	var out := []
	for hangar in ShipStorage.all_of(station):
		for record in hangar.stored():
			out.append(record.content_id)
	return out


func test_every_ea_trade_station_has_a_20_space_hangar() -> void:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	autofree(station)
	var hangars := ShipStorage.all_of(station)
	assert_eq(hangars.size(), 1)
	if hangars.size() == 1:
		assert_eq(hangars[0].capacity, 20)


func test_each_jovian_station_starts_with_six_shuttles_and_three_pilots() -> void:
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		var galaxy := _world(id)
		for station_name in JOVIAN:
			var station := _station(galaxy, station_name)
			var kept := _kept(station)
			assert_eq(kept.count(SHUTTLE), 6, "%s: %s's shuttles" % [id, station_name])
			var colonists := station.get_crew().filter(func(c: Character) -> bool:
				return galaxy.state.air_groups.wing_of(c.pilot_id) != "" \
						and c.faction.resource_name == "Jovian Colonies")
			assert_eq(colonists.size(), 3, "%s: %s has a pilot for each" % [id, station_name])
		var io := _station(galaxy, "Io Trade Station")
		var io_kept := _kept(io)
		assert_eq(io_kept.count(&"b5:aurora_starfury"), 5, "%s: Io's fighters" % id)
		var company := galaxy.factions.find_by_name("Interplanetary Expeditions")
		var companys := 0
		for hangar in ShipStorage.all_of(io):
			for record in hangar.stored():
				if record.content_id == SHUTTLE and record.faction_id == company.faction_id:
					companys += 1
		assert_eq(companys, 2, "%s: the company based at Io" % id)
		assert_eq(io_kept.count(SHUTTLE) - companys, 6, "%s: Io's own shuttles" % id)
		assert_eq(io_kept.size(), 13, "%s: nothing else at Io" % id)
		remove_child(galaxy)
		galaxy.free()


func test_io_and_babylon_5_have_three_shuttle_pilots_each() -> void:
	# Owner, 2026-12-23 (#63): for the shuttles they keep, besides their fighter pilots.
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		var galaxy := _world(id)
		var b5 := galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5") as Ship
		for place: Array in [[_station(galaxy, "Io Trade Station"), "Io Cargo Flight"], [b5, "B5 Cargo Flight"]]:
			var pilots := galaxy.state.air_groups.pilots(place[0].ship_id, place[1])
			assert_eq(pilots.size(), 3, "%s: %s" % [id, place[1]])
			assert_eq(CommanderCargo.fleet_limit(place[0]), 3, "%s: %s" % [id, place[1]])
			assert_not_null(place[0].get_component(CargoDesk))
		remove_child(galaxy)
		galaxy.free()


func test_each_moon_station_has_two_pilots_and_starfuries_more_than_its_patrol() -> void:
	# Owner, 2026-12-23 (#70): patrols come first, so without them none is free to escort.
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		var galaxy := _world(id)
		for station_name: String in JOVIAN + ["Io Trade Station"]:
			var station := _station(galaxy, station_name)
			var wing := "Io Wing" if station_name.begins_with("Io") else station_name.get_slice(" ", 0) + " Patrol"
			var want := station.faction.get_doctrine().station_patrols.under_threat + 2  # At its largest.
			assert_eq(galaxy.state.air_groups.pilots(station.ship_id, wing).size(), want, "%s: %s" % [id, wing])
			assert_eq(_kept(station).count(&"b5:aurora_starfury"), want, "%s: %s" % [id, station_name])
		remove_child(galaxy)
		galaxy.free()


func test_each_jovian_station_has_five_earthforce_starfuries_and_pilots() -> void:
	# Owner, 2026-12-22: every station without Starfuries gets some, kept (not
	# for sale), and as many Earthforce pilots: three for its patrol and, 2026-12-23, two
	# to escort. They are listed
	# before the shuttles, so a pilot launching for a patrol takes a Starfury.
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		var scenario := load(Content.path_of(id)) as Scenario
		for entry in scenario.ships:
			if entry.ship_name in JOVIAN:
				assert_eq(entry.keep_in_stock.get(&"b5:aurora_starfury", 0), 5,
						"%s: %s keeps its Starfuries" % [id, entry.ship_name])
		var galaxy := _world(id)
		for station_name in JOVIAN:
			var station := _station(galaxy, station_name)
			assert_eq(_kept(station).count(&"b5:aurora_starfury"), 5, "%s: %s" % [id, station_name])
			var pilots := station.get_crew().filter(func(c: Character) -> bool:
				return galaxy.state.air_groups.wing_of(c.pilot_id) != "" \
						and c.faction.resource_name == "Earthforce")
			assert_eq(pilots.size(), 5, "%s: %s's Earthforce pilots" % [id, station_name])
			if pilots.is_empty():
				continue
			assert_eq(pilots[0].wing_carrier_id, station.ship_id,
					"in the station's air group, so they may claim its patrols (ObjectiveBoard._in_scope)")
			var picked := ShipLaunch.pick_craft(station, pilots[0])
			var record := picked.get("record") as ObjectRecord
			assert_not_null(record, "%s: %s's pilot may take one: %s" % [id, station_name, picked])
			if record:
				assert_eq(record.content_id, &"b5:aurora_starfury", "a patrol launches a Starfury")
		remove_child(galaxy)
		galaxy.free()


func test_a_continued_world_is_not_stocked_again() -> void:
	var galaxy := _world(&"b5:testbox")
	assert_eq(WorldSave.save(galaxy, store, 60), OK)
	remove_child(galaxy)
	galaxy.free()
	var back: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(back)
	back.scenario_id = &"b5:testbox"
	assert_true(back.continue_world(WorldSave.load_from(store)))
	var kept := _kept(_station(back, "Europa Trade Station"))
	assert_eq(kept.count(SHUTTLE), 6, "the saved six shuttles, not twelve")
	assert_eq(kept.size(), 11, "and its five Starfuries, not ten")
