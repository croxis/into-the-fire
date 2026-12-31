extends GutTest
## The Sandbox's starts for new players (#89, owner 2026-12-27): Earthforce, the
## Raiders aboard their carrier, and Interplanetary Expeditions at Io, Babylon 5 or Proxima;
## and Babylon 5, there alone (owner, 2026-12-31).
## Nobody is left without a place to start or a reason why. The join screen's two tabs.

const IPX := "Interplanetary Expeditions"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const JoinGame := preload("res://ui/join_game/join_game.tscn")

var galaxy: Galaxy
var raiders: Faction
var ipx: Faction


func before_each() -> void:
	galaxy = _world()
	assert_true(galaxy.start_new_world())  # The Sandbox, the default.
	raiders = galaxy.factions.find_by_name("Raiders")
	ipx = galaxy.factions.find_by_name(IPX)


func after_each() -> void:
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _world() -> Galaxy:
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	return world


func _ship(ship_name: String, world := galaxy) -> Ship:
	for system in world.zones.systems():
		for ship in system.get_ships():
			if ship.name == ship_name:
				return ship
	return null


func _offered(faction: Faction, world := galaxy) -> Array:
	var out := []
	for here: Array in world.spawns.spawn_points(faction).values():
		out.append_array(here)
	return out


func _menu(factions: FactionRegistry = galaxy.factions) -> Control:
	var menu: Control = JoinGame.instantiate()
	add_child_autofree(menu)
	menu.build_faction_menu(factions)
	return menu


func _track_buttons(menu: Control) -> Array:
	return menu.tracks.get_children().filter(func(c: Node) -> bool: return c is Button)


## Presses the Simple tab's button for [param faction], and answers as the server would.
func _pick(menu: Control, faction: Faction) -> void:
	for button: Button in _track_buttons(menu):
		if button.text == faction.resource_name:
			button.button_pressed = true
			button.pressed.emit()
	var points := galaxy.spawns.spawn_points(faction)
	menu.show_spawn(faction.resource_name, points, {}, galaxy.spawns.start_info(faction, points))


## The ships [param tree] offers to pick.
func _places_in(tree: Tree) -> Array:
	var out := []
	var item := tree.get_root()
	while item:
		if item.get_metadata(0) != null:
			out.append(item.get_metadata(0)[1])
		item = item.get_next_in_tree()
	return out


## [param who] flying a cargo shuttle by [param near], which is then lost.
func _lose_ship_near(who: Character, near: Ship) -> void:
	var ship := Content.instantiate(SHUTTLE) as Ship
	ship.ship_id = galaxy.ids.next_ship()
	near.get_current_system().add_ship(ship)
	ship.faction_id = who.faction_id
	ship.global_position = near.global_position + Vector3(0, 5000, 0)
	var data := who.serialize()
	who.current_ship.get_node("Crew").remove_passenger(who)
	who.free()
	ship.spawn_crew(data)
	ship.destroy()
	await wait_process_frames(2)


# The tracks -------------------------------------------------------------------------

func test_the_sandbox_has_four_tracks_in_order() -> void:
	var tracks := galaxy.factions.all().filter(func(f: Faction) -> bool: return f.track > 0)
	tracks.sort_custom(func(a: Faction, b: Faction) -> bool: return a.track < b.track)
	assert_eq(tracks.map(func(f: Faction) -> String: return f.resource_name), ["Earthforce", "Raiders", IPX, "Babylon 5"])


func test_the_other_scenarios_have_none() -> void:
	for id: StringName in [&"b5:pvp", &"b5:pve", &"b5:testbox"]:
		for f in (load(Content.path_of(id)) as Scenario).factions:
			assert_eq(f.track, 0, "%s in %s" % [f.name, id])


func test_tracks_reach_clients() -> void:
	var data := galaxy.factions.to_data()
	assert_eq(FactionRegistry.from_data(data).find_by_name("Raiders").track, 2)
	for entry: Dictionary in data.factions:
		entry.erase("track")
	assert_eq(FactionRegistry.from_data(data).find_by_name("Raiders").track, 0)


func test_a_continued_world_has_the_scenarios_tracks_and_starts() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 60), OK)
	remove_child(galaxy)
	galaxy.free()
	galaxy = _world()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	store.close()
	ipx = galaxy.factions.find_by_name(IPX)
	assert_eq(ipx.track, 3)
	assert_eq(_offered(ipx), ["Io Trade Station", "Babylon 5", "Proxima Station"])
	assert_eq(ipx.base_id, _ship("Io Trade Station").ship_id)
	assert_eq(_offered(galaxy.factions.find_by_name("Babylon 5")), ["Babylon 5"])


func test_a_scenario_checks_its_tracks_and_starts() -> void:
	var bad := Scenario.new()
	var a := ScenarioFaction.new()
	a.name = "A"
	a.track = 1
	bad.factions = [a] as Array[ScenarioFaction]
	assert_eq(ScenarioLoader.validate(bad, Content.registry).size(), 1, "takes no players")
	a.accept_players = true
	assert_eq(ScenarioLoader.validate(bad, Content.registry).size(), 0)
	a.starts_at = PackedStringArray(["Nowhere"])
	assert_eq(ScenarioLoader.validate(bad, Content.registry).size(), 1, "no such ship")
	a.starts_at = PackedStringArray()
	var b := a.duplicate() as ScenarioFaction
	b.name = "B"
	bad.factions = [a, b] as Array[ScenarioFaction]
	assert_eq(ScenarioLoader.validate(bad, Content.registry).size(), 2, "the same place twice")


# Raiders ------------------------------------------------------------------------------

func test_raiders_are_offered_their_carrier_first_and_the_rest_as_under_cover() -> void:
	var points := galaxy.spawns.spawn_points(raiders)
	assert_eq(_offered(raiders)[0], "Raider Carrier")
	var info := galaxy.spawns.start_info(raiders, points)
	assert_eq(info.note, "")
	var hidden := []
	for here: Array in info.advanced.values():
		hidden.append_array(here)
	assert_does_not_have(hidden, "Raider Carrier")
	assert_eq(hidden.size(), _offered(raiders).size() - 1)


func test_with_no_carrier_raiders_are_told_when_one_comes() -> void:
	_ship("Raider Carrier").destroy()
	assert_does_not_have(_offered(raiders), "Raider Carrier")
	var clock: ArrivalClock = galaxy.state.arrivals["Raider carrier"]
	clock.next_tick = NetworkTime.tick + roundi(20 * 60 / NetworkTime.ticktime)
	var note: String = galaxy.spawns.start_info(raiders, galaxy.spawns.spawn_points(raiders)).note
	assert_string_contains(note, "The next Raider carrier comes in about 20 min.")
	assert_string_contains(note, "under cover")


func test_a_full_carrier_is_not_offered_and_they_are_told() -> void:
	_ship("Raider Carrier").get_node("Crew").max_crew = 0
	assert_does_not_have(_offered(raiders), "Raider Carrier")
	assert_string_contains(galaxy.spawns.start_info(raiders, galaxy.spawns.spawn_points(raiders)).note,
			"no room now aboard Raider Carrier")


func test_with_nowhere_at_all_they_are_still_told_why() -> void:
	_ship("Raider Carrier").destroy()
	galaxy.spawns.undercover_starts = {}
	assert_eq(_offered(raiders), [])
	var note: String = galaxy.spawns.start_info(raiders, {}).note
	assert_string_contains(note, "Try again then, or pick another faction.")


func test_with_no_carrier_due_the_reason_names_no_time() -> void:
	_ship("Raider Carrier").get_node("Crew").max_crew = 0
	galaxy.arrivals.rules.clear()
	var note: String = galaxy.spawns.start_info(raiders, galaxy.spawns.spawn_points(raiders)).note
	assert_string_contains(note, "You can start under cover")
	galaxy.spawns.undercover_starts = {}
	assert_string_contains(galaxy.spawns.start_info(raiders, {}).note, "Try again in a while")


# Refused ------------------------------------------------------------------------------

func test_a_refused_start_brings_the_picker_back() -> void:
	var flow := JoinFlow.new(galaxy)
	add_child_autofree(flow)
	var peer := multiplayer.get_unique_id()
	galaxy.get_node("Players").check_player("Ann", "pw", peer)
	galaxy.ready_to_spawn.emit()
	_pick(flow.menu, raiders)
	_ship("Raider Carrier").destroy()  # After it was offered.
	flow.menu._on_join_faction_button_pressed()
	assert_true(flow.menu.visible)
	assert_true(flow.menu.note_label.visible)
	assert_string_contains(flow.menu.note_label.text, flow.menu.REFUSED)
	assert_string_contains(flow.menu.note_label.text, "The next Raider carrier")
	assert_true(flow.menu.get_node("JoinFactionButton").disabled, "under cover is not picked for them")
	_pick(flow.menu, ipx)
	assert_false(flow.menu.note_label.visible)
	flow.menu._on_join_faction_button_pressed()
	assert_false(flow.menu.visible)


func test_a_second_request_from_the_world_does_not_open_the_picker() -> void:
	galaxy.get_node("Players").check_player("Ann", "pw", multiplayer.get_unique_id())
	galaxy.spawns.request_spawn(IPX, "", "")
	watch_signals(galaxy.spawns)
	galaxy.spawns.request_spawn(IPX, "", "")
	assert_signal_not_emitted(galaxy.spawns, "spawn_refused")


# Interplanetary Expeditions -------------------------------------------------------------

func test_expeditions_players_start_at_io_babylon_5_or_proxima() -> void:
	assert_eq(_offered(ipx), ["Io Trade Station", "Babylon 5", "Proxima Station"], "its base first")
	assert_eq(ipx.base_id, _ship("Io Trade Station").ship_id, "which stays where it was")
	for other: String in ["Earthforce", "Jovian Colonies"]:
		assert_does_not_have(_offered(galaxy.factions.find_by_name(other)), "Proxima Station", other)


func test_they_have_what_a_trader_needs_at_each() -> void:
	var player_id := 10
	for place: String in _offered(ipx):
		var station := _ship(place)
		player_id += 1
		var who := galaxy.spawns.enter_world(station, "Trader %d" % player_id, ipx, 0, player_id)
		assert_eq(who.current_console, station.ready_room(), "%s: in the ready room" % place)
		assert_eq([who.wing, who.wing_carrier_id], ["", 0], "%s: in none of its fighter wings" % place)
		var rows := ShipLaunch.choices_for(station, who, galaxy.ids).filter(func(r: Dictionary) -> bool:
				return r.content_id == String(SHUTTLE))
		assert_gt(rows.size(), 0, "%s: a cargo shuttle to fly" % place)
		var market := Market.aboard(who)
		assert_not_null(market, place)
		if rows.is_empty() or market == null:
			continue
		var bought := false
		for good in market.goods():
			var price := market.quote_buy(good, 1)
			if not bought and market.sells_up_to(good) > 0 and price <= 1000:
				bought = market.trade(who, good, 1, false, price, false, rows[0].id) == ""
		assert_true(bought, "%s: something they can pay for, into that shuttle" % place)
		assert_eq(ShipLaunch.launch(station, who, galaxy.ids, rows[0].id), "", place)


func test_they_come_back_where_they_may_start() -> void:
	for place: String in ["Babylon 5", "Proxima Station"]:
		var station := _ship(place)
		# From Io, so no air group of this station's is what brings them back.
		var who := galaxy.spawns.enter_world(_ship("Io Trade Station"), "Ann", ipx, 0, 40 + place.length())
		var id := who.pilot_id
		await _lose_ship_near(who, station)
		var back := galaxy.zones.character_by_pilot_id(id)
		assert_not_null(back, place)
		if back:
			assert_eq(back.current_ship, station)


func test_its_npcs_do_not() -> void:
	var npc := _ship("Io Trade Station").spawn_crew(Character.pilot_data("NPC", ipx.faction_id, 0, galaxy.ids.next_pilot()))
	var id := npc.pilot_id
	await _lose_ship_near(npc, _ship("Proxima Station"))
	assert_null(galaxy.zones.character_by_pilot_id(id), "lost away from home, as before")


# Babylon 5 --------------------------------------------------------------------------------

func test_babylon_5s_players_start_at_babylon_5_alone() -> void:
	var station := galaxy.factions.find_by_name("Babylon 5")
	assert_eq(_offered(station), ["Babylon 5"], "not the Hyperion, above them")
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())
	watch_signals(galaxy.spawns)
	galaxy.spawns.request_spawn("Babylon 5", "", "EASS Hyperion")
	assert_signal_emitted(galaxy.spawns, "spawn_refused", "a client's own pick")
	var id := (players.get_node("Ann") as Player).player_id
	assert_null(galaxy.zones.player_character(id))
	galaxy.spawns.request_spawn("Babylon 5", "", SpawnService.RANDOM)
	assert_eq(galaxy.zones.player_character(id).current_ship, _ship("Babylon 5"), "nor at random")


func test_with_babylon_5_gone_or_full_they_are_told_why() -> void:
	var station := galaxy.factions.find_by_name("Babylon 5")
	_ship("Babylon 5").get_node("Crew").max_crew = 0
	assert_eq(_offered(station), [])
	assert_string_contains(galaxy.spawns.start_info(station, {}).note, "no room now aboard Babylon 5")
	_ship("Babylon 5").free()
	assert_eq(_offered(station), [])
	assert_eq(galaxy.spawns.start_info(station, {}).note,
			"Babylon 5: no ship or station to start from now. Pick another faction.")
	ipx.starts_with_own = true
	assert_eq(_offered(ipx), ["Io Trade Station", "Proxima Station"], "a company's base counts as its own")


# The join screen --------------------------------------------------------------------------

func test_the_simple_tab_has_the_tracks_with_their_descriptions() -> void:
	var menu := _menu()
	assert_true(menu.tabs.tabs_visible)
	assert_eq(menu.tabs.current_tab, menu.Tab.SIMPLE)
	assert_eq(_track_buttons(menu).map(func(b: Button) -> String: return b.text), ["Earthforce", "Raiders", IPX, "Babylon 5"])
	var texts: Array = menu.tracks.get_children().filter(func(c: Node) -> bool: return c is Label) \
			.map(func(l: Label) -> String: return l.text)
	assert_eq(texts, ["Earthforce", "Raiders", IPX, "Babylon 5"].map(func(title: String) -> String:
			return galaxy.factions.find_by_name(title).description))
	menu.build_faction_menu(galaxy.factions)
	assert_eq(_track_buttons(menu).size(), 4, "shown again, not twice")


func test_the_simple_tab_picks_the_first_place() -> void:
	var menu := _menu()
	assert_true(menu.get_node("JoinFactionButton").disabled)
	var wanted := {"Earthforce": "Random", "Raiders": "Raider Carrier", "Babylon 5": "Babylon 5", IPX: "Io Trade Station"}
	for title: String in wanted:
		_pick(menu, galaxy.factions.find_by_name(title))
		assert_eq(menu.start_tree.get_selected().get_text(0), wanted[title])
		assert_false(menu.get_node("JoinFactionButton").disabled)
	watch_signals(menu)
	menu._on_join_faction_button_pressed()
	assert_signal_emitted_with_parameters(menu, "request_spawn",
			[IPX, String(_ship("Io Trade Station").get_current_system().name), "Io Trade Station", ""])


func test_the_simple_tab_offers_only_the_carrier_and_only_io() -> void:
	# Owner, 2026-12-27: under cover starts, and Babylon 5 and Proxima, are on Advanced.
	var menu := _menu()
	for faction: Faction in [raiders, ipx]:
		_pick(menu, faction)
		assert_eq(_places_in(menu.start_tree), ["Raider Carrier"] if faction == raiders else ["Io Trade Station"])


func test_the_advanced_tab_offers_every_place() -> void:
	var menu := _menu()
	menu.tabs.current_tab = menu.Tab.ADVANCED
	for faction: Faction in [raiders, ipx]:
		var item: TreeItem = menu.faction_tree.get_root()
		while item.get_text(0) != faction.resource_name:
			item = item.get_next_in_tree()
		item.select(0)
		var points := galaxy.spawns.spawn_points(faction)
		menu.show_spawn(faction.resource_name, points, {}, galaxy.spawns.start_info(faction, points))
		assert_eq(_places_in(menu.spawn_tree), _offered(faction))


func test_with_nothing_left_on_the_simple_tab_it_points_to_the_other() -> void:
	var menu := _menu()
	_ship("Raider Carrier").destroy()
	_ship("Io Trade Station").get_node("Crew").max_crew = 0
	for faction: Faction in [raiders, ipx]:
		_pick(menu, faction)
		assert_eq(_places_in(menu.start_tree), [])
		assert_string_contains(menu.note_label.text, menu.MORE_PLACES)
		assert_true(menu.get_node("JoinFactionButton").disabled)


func test_the_advanced_tab_lists_every_faction() -> void:
	var menu := _menu()
	menu.tabs.current_tab = menu.Tab.ADVANCED
	var listed := []
	var item: TreeItem = menu.faction_tree.get_root().get_first_child()
	while item:
		if item.is_selectable(0):
			listed.append(item.get_text(0))
		item = item.get_next_in_tree()
	for f in galaxy.factions.all():
		assert_eq(f.resource_name in listed, f.accept_players, f.resource_name)


func test_each_tab_keeps_to_its_own_pick() -> void:
	var menu := _menu()
	_pick(menu, raiders)
	menu.tabs.current_tab = menu.Tab.ADVANCED
	assert_true(menu.get_node("JoinFactionButton").disabled, "nothing picked on this one")
	menu.show_spawn("Raiders", {"x": ["Late"]})
	assert_null(menu.spawn_tree.get_root(), "an answer for the other tab")
	watch_signals(menu)
	menu.tabs.current_tab = menu.Tab.SIMPLE
	assert_signal_emitted_with_parameters(menu, "request_faction", ["Raiders"])


func test_a_scenario_with_no_tracks_shows_the_plain_list() -> void:
	var plain := FactionRegistry.new()
	plain.create("Narn Regime", true)
	var menu := _menu(plain)
	assert_false(menu.tabs.tabs_visible)
	assert_eq(menu.tabs.current_tab, menu.Tab.ADVANCED)
	menu.build_faction_menu(galaxy.factions)
	assert_true(menu.tabs.tabs_visible)
	assert_eq(menu.tabs.current_tab, menu.Tab.SIMPLE, "the next world has some")
