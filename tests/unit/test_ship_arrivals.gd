extends GutTest
## A new Raider carrier in the Sandbox every hour of game time (#60; owner,
## 2026-12-22): on time, stocked and crewed like the first, off a beam in
## hyperspace, within a limit if one is set, and still due after a reload.

const KeepOff := preload("res://ai/tasks/crew/keep_off_beacons.gd")
const HOUR := 3600 * 60  # Ticks.

var galaxy: Galaxy
var store: SaveStore
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = _new_galaxy()
	galaxy.start_new_world()  # The Sandbox, the default.


func after_each() -> void:
	NetworkTime._tick = _saved_tick
	if store:
		store.close()
		store = null


func _new_galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	return g


func _carriers(g: Galaxy = galaxy) -> Array[Ship]:
	var out: Array[Ship] = []
	for ship in g.zones.hyperspace().get_ships():
		if ship.faction and ship.faction.resource_name == "Raiders" and ship.is_capital \
				and not ship.is_queued_for_deletion():
			out.append(ship)
	return out


func _named(ship_name: String, g: Galaxy = galaxy) -> Ship:
	for ship in _carriers(g):
		if ship.name == ship_name:
			return ship
	return null


## What a carrier has aboard: everything that must be like the first one's.
func _fit(ship: Ship) -> Dictionary:
	var stored := {}
	var covers := []
	for hangar in ShipStorage.all_of(ship):
		for r in hangar.stored():
			stored[r.content_id] = stored.get(r.content_id, 0) + 1
			if r.transponder:
				covers.append([r.content_id, r.transponder.faction_id])
	var seats := {}
	for c in ship.get_crew():
		seats[String(ship.get_path_to(c.current_console)) if c.current_console else String(c.name)] = c.rank_name()
	return {"stored": stored, "covers": covers, "seats": seats, "keeps": ship.keep_in_stock,
			"fund": ship.galaxy.state.economy.ledger.account(Account.Owner.STATION, ship.ship_id,
					Account.FUND_OPERATING).balance,
			"supplies": ship.cargo.contents(), "captain": ship.ownership != null
					and ship.ownership.captain_pilot_id != 0}


# On time --------------------------------------------------------------------

func test_a_new_carrier_comes_every_hour() -> void:
	assert_eq(_carriers().size(), 1, "the first is there at the start")
	galaxy.arrivals.server_tick(1000 + HOUR - 1)
	assert_eq(_carriers().size(), 1, "not a tick early")
	galaxy.arrivals.server_tick(1000 + HOUR)
	assert_eq(_carriers().size(), 2)
	galaxy.arrivals.server_tick(1000 + 2 * HOUR - 1)
	assert_eq(_carriers().size(), 2)
	galaxy.arrivals.server_tick(1000 + 2 * HOUR)
	assert_eq(_carriers().size(), 3)
	var ids := _carriers().map(func(s: Ship) -> int: return s.ship_id)
	assert_eq(_carriers().map(func(s: Ship) -> String: return String(s.name)),
			["Raider Carrier", "Raider Carrier 2", "Raider Carrier 3"])
	assert_true(ids[0] < ids[1] and ids[1] < ids[2], "IDs of their own: %s" % [ids])


func test_it_is_stocked_and_crewed_like_the_first() -> void:
	var first := _fit(_named("Raider Carrier"))
	galaxy.arrivals.server_tick(1000 + HOUR)
	var second := _named("Raider Carrier 2")
	assert_eq(_fit(second), first)
	assert_eq(first.stored, {&"b5:raider_fighter": 24, &"b5:ea_shuttle_cargo": 2})
	assert_eq(first.covers.size(), 2, "both shuttles hacked")
	assert_eq(first.seats.size(), 15, "seven at their consoles, four fighter pilots (#74) and four more for wings (#113)")
	assert_eq(first.fund, 20_000)


func test_raider_players_can_start_aboard_it() -> void:
	galaxy.arrivals.server_tick(1000 + HOUR)
	_named("Raider Carrier").leave()
	await wait_process_frames(2)
	var raiders := galaxy.factions.find_by_name("Raiders")
	var at := SpawnService.resolve_spawn_point(galaxy.spawns.spawn_points(raiders), "", "")
	assert_eq(at, [String(galaxy.zones.hyperspace().name), "Raider Carrier 2"])


func test_a_lost_fighters_pilot_comes_back_to_the_carrier_it_was_based_at() -> void:
	galaxy.arrivals.server_tick(1000 + HOUR)
	galaxy.arrivals.server_tick(1000 + 2 * HOUR)
	var raiders := galaxy.factions.find_by_name("Raiders")
	var home := _named("Raider Carrier 3")
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var fighter := Content.instantiate(&"b5:raider_fighter") as Ship
	fighter.ship_id = galaxy.ids.next_ship()
	ran.add_ship(fighter)
	fighter.faction_id = raiders.faction_id
	fighter.ownership = ShipOwnership.for_faction(raiders.faction_id, home.ship_id)
	fighter.spawn_crew(Character.pilot_data("Player", raiders.faction_id, 0, galaxy.ids.next_pilot(), 7))
	fighter.destroy()
	await wait_process_frames(2)  # The fighter and the pilot it had go at the end of the frame.
	assert_eq(galaxy.zones.player_character(7).current_ship, home)


func test_a_paused_world_makes_none() -> void:
	# EmptyPause stops the tree, and with it netfox's ticks: the only clock it has.
	NetworkTime._tick = 1000 + HOUR
	await wait_physics_frames(5)
	assert_eq(_carriers().size(), 1, "no tick, no carrier, whatever the frames do")
	NetworkTime.after_tick.emit(NetworkTime.ticktime, 1000 + HOUR)
	assert_eq(_carriers().size(), 2, "the tick brings it")


func test_only_the_sandbox_has_them() -> void:
	for id: StringName in [&"b5:pve", &"b5:pvp", &"b5:testbox"]:
		assert_eq((load(Content.path_of(id)) as Scenario).arrivals.size(), 0, id)
	var rule := (load(Content.path_of(&"b5:sandbox")) as Scenario).arrivals[0]
	assert_eq([rule.every_seconds, rule.limit], [3600.0, 0], "every hour, no limit (owner)")


# The limit ------------------------------------------------------------------

func test_a_limit_holds_and_a_loss_makes_room() -> void:
	galaxy.arrivals.rules[0].limit = 2
	for hour in [1, 2, 3]:
		galaxy.arrivals.server_tick(1000 + hour * HOUR)
	assert_eq(_carriers().size(), 2, "the first one counts")
	_named("Raider Carrier").leave()
	await wait_process_frames(2)
	galaxy.arrivals.server_tick(1000 + 4 * HOUR - 1)
	assert_eq(_carriers().size(), 1, "it comes on the hour, not as soon as there is room")
	galaxy.arrivals.server_tick(1000 + 4 * HOUR)
	assert_eq(_carriers().size(), 2)
	assert_not_null(_named("Raider Carrier 3"), "hours it stayed away use up no number")


# Where ----------------------------------------------------------------------

func test_every_spot_is_off_the_beam_and_clear_of_beacons_and_ships() -> void:
	var hs := galaxy.zones.hyperspace()
	var first := _named("Raider Carrier")
	var sensor := first.sensor
	var spots := []
	for i in 40:
		var at := galaxy.arrivals.find_spot(galaxy.arrivals.rules[0])
		assert_true(at.is_finite())
		assert_almost_eq(hs.beams.distance_from(at), 3300.0, 1.0)
		assert_gt(hs.beams.signal_at(at, sensor).get("strength", 0.0), 0.0, "its own sensor reads the beam")
		assert_eq(KeepOff.clear_of_beacons(at, hs), at, "its helmsman stays there")
		assert_gt(at.distance_to(first.global_position), ShipArrivals.CLEAR_OF_SHIPS)
		spots.append(at)
	assert_gt((spots[0] as Vector3).distance_to(spots[1]), 1.0, "random")


func test_with_no_place_to_be_it_tries_again_a_minute_later() -> void:
	galaxy.arrivals.rules[0].beam_distance = 0.0  # On the beam, but the only one is gone:
	var beams: Array = galaxy.zones.hyperspace().beams.list()
	var kept := beams.duplicate()
	beams.clear()
	galaxy.arrivals.server_tick(1000 + HOUR)
	assert_eq(_carriers().size(), 1)
	beams.assign(kept)
	galaxy.arrivals.server_tick(1000 + HOUR + 3599)
	assert_eq(_carriers().size(), 1)
	galaxy.arrivals.server_tick(1000 + HOUR + 3600)
	assert_eq(_carriers().size(), 2)


# Saves ----------------------------------------------------------------------

func _save(tick: int) -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, tick), OK)
	remove_child(galaxy)
	galaxy.free()


func _continue() -> Galaxy:
	assert_eq(WorldSave.migrate(store), OK)
	var g := _new_galaxy()
	assert_true(g.continue_world(WorldSave.load_from(store)))
	return g


func test_a_reloaded_world_keeps_its_countdown_carriers_and_numbers() -> void:
	galaxy.arrivals.server_tick(1000 + HOUR)
	var fit := _fit(_named("Raider Carrier 2"))
	var spot := _named("Raider Carrier 2").global_position
	_save(1000 + HOUR + 600)
	var g := _continue()
	assert_eq(_carriers(g).size(), 2)
	assert_eq(_fit(_named("Raider Carrier 2", g)), fit, "and what it keeps from sale")
	assert_almost_eq(_named("Raider Carrier 2", g).global_position.distance_to(spot), 0.0, 0.01)
	g.arrivals.server_tick(1000 + 2 * HOUR - 1)
	assert_eq(_carriers(g).size(), 2)
	g.arrivals.server_tick(1000 + 2 * HOUR)
	assert_not_null(_named("Raider Carrier 3", g), "on the hour, by its next number")


func test_a_reload_does_not_refill_its_fund() -> void:
	galaxy.arrivals.server_tick(1000 + HOUR)
	var ledger := galaxy.state.economy.ledger
	var id := _named("Raider Carrier 2").ship_id
	assert_true(ledger.sink(ledger.account(Account.Owner.STATION, id, Account.FUND_OPERATING), 20_000, "spent"))
	_save(1000 + HOUR + 600)
	assert_eq(_fit(_named("Raider Carrier 2", _continue())).fund, 0)


func test_a_save_from_before_gets_its_next_carrier_an_hour_on() -> void:
	_save(5000)
	assert_eq(store.transaction([["DROP TABLE arrivals"], store.version_statement(15)]), OK)
	var g := _continue()
	g.arrivals.server_tick(5000 + HOUR - 1)
	assert_eq(_carriers(g).size(), 1)
	g.arrivals.server_tick(5000 + HOUR)
	assert_not_null(_named("Raider Carrier 2", g))


func test_a_shorter_interval_in_the_scenario_applies_to_a_saved_countdown() -> void:
	galaxy.state.arrivals["Raider carrier"].next_tick = 5000 + 9 * HOUR  # It was longer once.
	_save(5000)
	var g := _continue()
	assert_eq(g.state.arrivals["Raider carrier"].next_tick, 5000 + HOUR)


# The scenario ---------------------------------------------------------------

func test_mistakes_in_an_arrival_are_reported() -> void:
	var scenario := (load(Content.path_of(&"b5:sandbox")) as Scenario).duplicate()
	var good := scenario.arrivals[0] as ScenarioArrival
	var bad := good.duplicate() as ScenarioArrival
	bad.every_seconds = 0.0
	bad.limit = -1
	bad.ship = good.ship.duplicate()
	bad.ship.system = &"b5:ran"
	bad.ship.faction = "Nobody"
	bad.ship.near_body = &"io_station"
	scenario.arrivals.assign([good, bad, ScenarioArrival.new()])
	var errors := "\n".join(ScenarioLoader.validate(scenario, Content.registry))
	for part: String in ["listed twice", "every 0 seconds", "limit is below 0", "not hyperspace",
			"unknown faction 'Nobody'", "near a body", "has no name", "has no ship"]:
		assert_string_contains(errors, part)


func test_an_arrivals_scene_is_loaded_with_the_world() -> void:
	var scenario := Scenario.new()
	var arrival := ScenarioArrival.new()
	arrival.ship = ScenarioShip.new()
	arrival.ship.content_id = &"b5:raider_carrier"
	scenario.arrivals.assign([arrival])
	assert_eq(ScenarioLoader.scene_paths(scenario, Content.registry),
			PackedStringArray([Content.path_of(&"b5:raider_carrier")]))
