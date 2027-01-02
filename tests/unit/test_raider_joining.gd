extends GutTest
## Players join the Raiders in the Sandbox (#59, owner 2026-12-22): who may do
## what aboard the carrier, what it sells, where they come back after losing
## their ship, and starting under cover at a station. PvE's Raiders stay closed.

const FIGHTER := &"b5:raider_fighter"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const PEER := 0  # Nobody connected: no RPC is sent.

var galaxy: Galaxy
var raiders: Faction
var carrier: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.start_new_world()  # The Sandbox, the default.
	raiders = galaxy.factions.find_by_name("Raiders")
	for ship in galaxy.zones.hyperspace().get_ships():
		if ship.faction == raiders:
			carrier = ship


## A player who joined the Raiders aboard [param ship].
func _join(ship: Ship = null, player_id := 7) -> Character:
	return galaxy.spawns.enter_world(ship if ship else carrier, "Player %d" % player_id, raiders, PEER, player_id)


func _ship_named(ship_name: String) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.name == ship_name:
				return ship
	return null


func _fund() -> Account:
	return galaxy.state.economy.ledger.account(Account.Owner.STATION, carrier.ship_id, Account.FUND_OPERATING)


func _stored(ship: Ship, id: StringName) -> Array:
	var out := []
	for hangar in ShipStorage.all_of(ship):
		out.append_array(hangar.stored().filter(func(r: ObjectRecord) -> bool: return r.content_id == id))
	return out


# Joining and ranks -----------------------------------------------------------

func test_players_may_join_and_their_own_carrier_comes_first() -> void:
	assert_true(raiders.accept_players)
	var points := galaxy.spawns.spawn_points(raiders)
	assert_eq(SpawnService.resolve_spawn_point(points, "", ""),
			[String(galaxy.zones.hyperspace().name), "Raider Carrier"])


func test_pve_raiders_stay_closed() -> void:
	var pve := load(Content.path_of(&"b5:pve")) as Scenario
	for f in pve.factions:
		if f.name == "Raiders":
			assert_false(f.accept_players)


func test_a_recruit_gets_the_ready_room_the_vendor_and_turrets_only() -> void:
	var recruit := _join()
	assert_eq(recruit.rank_name(), "Recruit")
	for path in ["ReadyRoom", "ShipVendor", "Turret1", "Turret4"]:
		assert_eq((carrier.get_node("Consoles/" + path) as Console).refusal(recruit), "", path)
	for path in {"Helm": "Lieutenant", "DeckControl": "Lieutenant", "Bridge": "Captain"}:
		assert_string_contains((carrier.get_node("Consoles/" + path) as Console).refusal(recruit), "needs rank")


func test_its_officers_have_the_ranks_for_their_consoles() -> void:
	assert_eq((carrier.get_node("Consoles/Bridge") as Console).occupant.rank_name(), "Captain")
	assert_eq((carrier.get_node("Consoles/DeckControl") as Console).occupant.rank_name(), "Lieutenant")


func test_a_recruit_launches_a_borrowed_fighter() -> void:
	var id := _join().pilot_id
	assert_eq(ShipLaunch.launch(carrier, galaxy.zones.character_by_pilot_id(id), galaxy.ids), "")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	assert_eq(ship.scene_file_path, ResourceUID.ensure_path(Content.path_of(FIGHTER)))
	assert_eq(ship.ownership.owner_faction_id, raiders.faction_id, "the Raiders' own")


func test_a_recruit_may_take_a_hacked_shuttle() -> void:
	ShipStorage.number_stored([carrier] as Array[SpaceObject], galaxy.ids)
	assert_eq(ShipLaunch.launch(carrier, _join(), galaxy.ids, _stored(carrier, SHUTTLE)[0].object_id), "")


# The carrier's money and sales -----------------------------------------------

func test_the_carrier_starts_with_money_for_replacements() -> void:
	assert_eq(_fund().balance, 20_000)


func test_it_sells_fighters_but_keeps_twelve_and_the_shuttles() -> void:
	var offers := ShipSales.offers(carrier)
	assert_eq(offers.size(), 1, "no shuttles: %s" % [offers])
	assert_eq(offers[0].content_id, FIGHTER)
	assert_eq(offers[0].available, 12)


func test_a_raider_buys_a_fighter_from_it() -> void:
	var buyer := _join()
	var economy := galaxy.state.economy
	economy.ledger.mint(economy.wallet_of(buyer), 10_000, "test")
	var price := HangarUpkeep.replacement_price(FIGHTER)
	assert_eq(ShipSales.buy(carrier, buyer, FIGHTER, false), "")
	assert_eq(_fund().balance, 20_000 + price)
	assert_eq(_stored(carrier, FIGHTER).filter(func(r: ObjectRecord) -> bool:
			return r.ownership != null and r.ownership.owned_by(buyer)).size(), 1)


func test_only_its_own_side_buys_from_a_carrier() -> void:
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	galaxy.factions.clear_scores()
	var other := carrier.spawn_crew(Character.pilot_data("Visitor", ea.faction_id, 0, galaxy.ids.next_pilot(), 8))
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(other), 10_000, "test")
	assert_eq(ShipSales.buy(carrier, other, FIGHTER, false), "it sells to its own side only")


func test_a_ship_that_is_not_for_selling_sells_nothing() -> void:
	assert_eq(ShipSales.offers(_ship_named("EASS Hyperion")), [] as Array[Dictionary])


# Coming back -----------------------------------------------------------------

## [param who] flying a Raider fighter in [param system].
func _flying(who: Character, system: System) -> Ship:
	var fighter := Content.instantiate(FIGHTER) as Ship
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = raiders.faction_id
	fighter.global_position = Vector3(0, 9_000_000, 0)
	var data := who.serialize()
	who.current_ship.get_node("Crew").remove_passenger(who)
	who.free()
	fighter.spawn_crew(data)
	return fighter


func test_a_player_lost_in_another_system_comes_back_aboard_their_carrier() -> void:
	var who := _join()
	var id := who.pilot_id
	_flying(who, galaxy.zones.system_for_content(&"b5:ran")).destroy()
	await wait_process_frames(2)  # The fighter and the pilot it had go at the end of the frame.
	var back := galaxy.zones.character_by_pilot_id(id)
	assert_not_null(back)
	if back:
		assert_eq(back.current_ship, carrier)


func test_the_other_carrier_here_takes_them_when_the_nearest_is_full() -> void:
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	var full := _ship_named("Io Trade Station")
	full.get_node("Crew").max_crew = 0
	var who := galaxy.spawns.enter_world(_ship_named("Europa Trade Station"), "Ann", ea, PEER, 7)
	var id := who.pilot_id
	var lost := _flying(who, full.get_current_system())
	lost.faction_id = ea.faction_id
	lost.global_position = full.global_position + Vector3(0, 5000, 0)
	lost.destroy()
	await wait_process_frames(2)
	var back := galaxy.zones.character_by_pilot_id(id)
	assert_not_null(back)
	if back:
		assert_eq(back.current_ship.get_current_system(), full.get_current_system())


func test_an_npc_lost_in_another_system_does_not() -> void:
	var npc := carrier.spawn_crew(Character.pilot_data("NPC", raiders.faction_id, 0, galaxy.ids.next_pilot()))
	var id := npc.pilot_id
	_flying(npc, galaxy.zones.system_for_content(&"b5:ran")).destroy()
	await wait_process_frames(2)
	assert_null(galaxy.zones.character_by_pilot_id(id))


func test_nobody_picks_again_once_the_game_is_over() -> void:
	await _host_dies_with_no_carrier(true)
	assert_signal_not_emitted(galaxy.spawns, "died")


func test_with_no_carrier_left_the_player_picks_again() -> void:
	await _host_dies_with_no_carrier(false)
	assert_signal_emitted(galaxy.spawns, "died")


func _host_dies_with_no_carrier(game_over: bool) -> void:
	var peer := multiplayer.get_unique_id()
	var players: Players = galaxy.get_node("Players")
	players.check_player("Host", "pw", peer)
	var who := galaxy.spawns.enter_world(carrier, "Host", raiders, peer, players.find_player_by_netid(peer).player_id)
	var fighter := _flying(who, galaxy.zones.system_for_content(&"b5:ran"))
	carrier.destroy()
	galaxy.spawns.pick_again_seconds = 0.05
	watch_signals(galaxy.spawns)
	fighter.destroy()
	if game_over:
		galaxy.status.lose("Babylon 5")
	await wait_seconds(0.3)


# Starting under cover --------------------------------------------------------

const STATIONS := ["Babylon 5", "Callisto Trade Station", "Europa Trade Station", "Ganymede Trade Station", "Immolan Station",
		"Io Trade Station", "Proxima Station"]


func _loaners(player_id := 7) -> Array:
	var out := []
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			out.append_array(_stored(ship, FIGHTER).filter(func(r: ObjectRecord) -> bool:
					return r.ownership != null and player_id in r.ownership.allowed_players))
	return out


func test_raiders_may_start_at_every_station_with_a_market() -> void:
	var names := []
	for here: Array in galaxy.spawns.spawn_points(raiders).values():
		names.append_array(here)
	names.erase("Raider Carrier")
	names.sort()
	assert_eq(names, STATIONS)


func test_others_are_not_offered_them() -> void:
	var ea := galaxy.factions.find_by_name("Earthforce")
	for here: Array in galaxy.spawns.spawn_points(ea).values():
		assert_does_not_have(here, "Raider Carrier")


func test_starting_under_cover_gives_a_hacked_fighter_and_a_cover() -> void:
	for station_name: String in STATIONS:
		var station := _ship_named(station_name)
		var spy := _join(station, STATIONS.find(station_name) + 20)
		assert_eq(spy.faction, raiders)
		assert_eq(spy.shown_faction_id, station.faction_id, station_name)
		assert_eq(spy.current_console, station.ready_room(), station_name)
		assert_eq(spy.wing, "", "in no wing of %s" % station_name)
		assert_eq(galaxy.state.air_groups.carrier_of(spy.pilot_id), 0)
		assert_eq(ShipLaunch.launch(station, spy, galaxy.ids), "", station_name)
		var ship := galaxy.zones.character_by_pilot_id(spy.pilot_id).current_ship
		assert_eq(ship.scene_file_path, ResourceUID.ensure_path(Content.path_of(FIGHTER)))
		assert_eq(ship.faction, raiders)
		assert_eq(ship.shown_faction_id, station.faction_id, "it broadcasts %s's" % station_name)
		assert_eq(ship.ownership.owner_faction_id, raiders.faction_id)


func test_the_fighter_is_only_theirs_to_fly_and_never_for_sale() -> void:
	var io := _ship_named("Io Trade Station")
	var spy := _join(io)
	var id: int = _loaners()[0].object_id
	var other := _join(io, 8)
	assert_ne(ShipLaunch.launch(io, other, galaxy.ids, id), "")
	assert_false(ShipSales.offers(io).any(func(o: Dictionary) -> bool: return o.content_id == FIGHTER))
	assert_ne(ShipSales.sell(io, spy, id), "", "it is the Raiders'")


func test_starting_again_moves_the_fighter_they_left() -> void:
	var spy := _join(_ship_named("Io Trade Station"))
	var id: int = _loaners()[0].object_id
	spy.current_ship.get_node("Crew").remove_passenger(spy)
	spy.free()
	var again := _join(_ship_named("Europa Trade Station"))
	assert_eq(_loaners().size(), 1, "one each")
	assert_eq(_loaners()[0].object_id, id)
	assert_eq(_loaners()[0].ownership.assigned_pilot_id, again.pilot_id)
	assert_eq(_stored(_ship_named("Io Trade Station"), FIGHTER).size(), 0)


func test_a_station_with_a_full_hangar_is_not_offered() -> void:
	var io := _ship_named("Io Trade Station")
	ShipStorage.all_of(io)[0].capacity = ShipStorage.all_of(io)[0].spaces_used()
	for here: Array in galaxy.spawns.spawn_points(raiders).values():
		assert_does_not_have(here, "Io Trade Station")


func test_a_spy_back_without_a_ship_is_lent_one() -> void:
	# A crash before the next save loses the fighter; the journal keeps the pilot.
	var io := _ship_named("Io Trade Station")
	var spy := _join(io)
	ShipStorage.all_of(io)[0].take(_loaners()[0])
	assert_eq(_loaners().size(), 0)
	UndercoverStart.lend_if_stranded(spy)
	assert_eq(_loaners().size(), 1)
	UndercoverStart.lend_if_stranded(spy)
	assert_eq(_loaners().size(), 1, "one each")


func test_the_fighter_moved_is_mended() -> void:
	# Nobody pays to repair a lent ship kept at another side's station.
	var spy := _join(_ship_named("Io Trade Station"))
	_loaners()[0].health = ObjectRecord.Hull.new()
	_loaners()[0].health.hull = 5
	spy.current_ship.get_node("Crew").remove_passenger(spy)
	spy.free()
	_join(_ship_named("Europa Trade Station"))
	assert_eq(ShipLaunch.condition_of(_loaners()[0]), 1.0)


func test_a_full_hangar_never_costs_them_the_fighter_they_left() -> void:
	var spy := _join(_ship_named("Io Trade Station"))
	var europa := _ship_named("Europa Trade Station")
	ShipStorage.all_of(europa)[0].capacity = 0
	UndercoverStart.lend(europa, raiders, spy.pilot_id, 7)
	assert_eq(_loaners().size(), 1)


func test_clients_are_told_only_the_cover() -> void:
	var io := _ship_named("Io Trade Station")
	var crew := Character.pilot_data("Spy", raiders.faction_id, 0, galaxy.ids.next_pilot(), 9)
	crew["cover_faction_id"] = io.faction_id
	io.get_node("CrewMultiplayerSpawner").spawn(crew)  # As enter_world does, by spawn_crew.
	assert_eq(crew.faction_id, io.faction_id, "Godot sends this to every client")
	assert_does_not_have(crew, "cover_faction_id")


func test_a_spy_may_not_take_babylon_5s_consoles() -> void:
	# Ran lets players use any console, for play-testing.
	var b5 := _ship_named("Babylon 5")
	var spy := _join(b5)
	assert_ne((b5.get_node("Consoles/StationCommand") as Console).refusal(spy), "")
	assert_eq(b5.ready_room().refusal(spy), "")


func test_back_aboard_the_carrier_there_is_no_cover() -> void:
	var spy := _join(_ship_named("Io Trade Station"))
	var id := spy.pilot_id
	assert_eq(ShipLaunch.launch(spy.current_ship, spy, galaxy.ids), "")
	await wait_process_frames(2)
	galaxy.zones.character_by_pilot_id(id).current_ship.destroy()
	await wait_process_frames(2)
	var back := galaxy.zones.character_by_pilot_id(id)
	assert_not_null(back)
	if back:
		assert_eq(back.current_ship, carrier)
		assert_eq(back.cover_faction_id, 0)


func test_a_scenario_checks_its_undercover_starts() -> void:
	var bad := Scenario.new()
	bad.undercover_starts = {"Nobody": FIGHTER}
	assert_true(ScenarioLoader.validate(bad, Content.registry).size() > 0)
	var f := ScenarioFaction.new()
	f.name = "Raiders"
	bad.factions = [f] as Array[ScenarioFaction]
	bad.undercover_starts = {"Raiders": &"b5:water"}
	assert_true(ScenarioLoader.validate(bad, Content.registry).size() > 0)
	bad.undercover_starts = {"Raiders": FIGHTER}
	assert_eq(ScenarioLoader.validate(bad, Content.registry), PackedStringArray())
