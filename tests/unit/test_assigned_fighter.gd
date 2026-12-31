extends GutTest
## Joining a military (#88, owner 2026-12-27): a starting rank, a Starfury of the player's
## own, a base picked or a random one, and a ready room that lists that Starfury alone.
## In the Sandbox, mostly with Earthforce; Babylon 5 is a military too (#112). NPC pilots keep theirs.

const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const PEER := 0  # Nobody connected: no RPC is sent.

var galaxy: Galaxy
var earthforce: Faction
var b5: Ship
var hyperion: Ship


func before_each() -> void:
	galaxy = _galaxy()
	galaxy.start_new_world()  # The Sandbox, the default.
	_find(galaxy)


func after_each() -> void:
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	return g


func _find(g: Galaxy) -> void:
	earthforce = g.factions.find_by_name("Earthforce")
	for system in g.zones.systems():
		for ship in system.get_ships():
			if ship.faction and ship.faction.resource_name == "Babylon 5" and ship.is_station:
				b5 = ship
			elif ship.name == "EASS Hyperion":
				hyperion = ship


func _join(base: Ship, player_id := 7, faction := earthforce) -> Character:
	return galaxy.spawns.enter_world(base, "Player %d" % player_id, faction, PEER, player_id)


func _stored(base: Ship) -> Array[ObjectRecord]:
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(base):
		out.append_array(hangar.stored())
	return out


func _assigned(base: Ship, who: Character) -> Array:
	return _stored(base).filter(func(r: ObjectRecord) -> bool:
			return r.ownership != null and r.ownership.assigned_pilot_id == who.pilot_id)


func _starfuries(base: Ship) -> int:
	return _stored(base).filter(func(r: ObjectRecord) -> bool: return r.content_id == STARFURY).size()


## Empties [param base]'s hangars of its Starfuries.
func _strip(base: Ship) -> void:
	for hangar in ShipStorage.all_of(base):
		for r in hangar.stored().duplicate():
			if r.content_id == STARFURY:
				hangar.take(r)


func _rows(base: Ship, who: Character) -> Array[Dictionary]:
	return ShipLaunch.choices_for(base, who, galaxy.ids)


## [param who] launches in their Starfury from [param base]; the ship.
func _launch(base: Ship, who: Character) -> Ship:
	var id := who.pilot_id
	assert_eq(ShipLaunch.launch(base, who, galaxy.ids), "")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	ship.is_spawning = false
	return ship


# Rank ------------------------------------------------------------------------

func test_a_new_player_is_a_crewman_and_kept_off_command() -> void:
	var who := _join(hyperion)
	assert_eq(who.rank_name(), "Crewman")
	for path in ["Bridge", "Helm", "DeckControl"]:
		assert_string_contains((hyperion.get_node("Consoles/" + path) as Console).refusal(who), "needs rank", path)
	var at_b5 := _join(b5, 8)
	for path in ["StationCommand", "DeckControl"]:
		assert_string_contains((b5.get_node("Consoles/" + path) as Console).refusal(at_b5), "needs rank", path)
	assert_eq(_join(b5, 9, galaxy.factions.find_by_name("Babylon 5")).rank_name(), "Crewman", "Babylon 5's too")


func test_a_starting_rank_must_be_on_the_ladder() -> void:
	var scenario := (load(Content.path_of(&"b5:sandbox")) as Scenario).duplicate(true) as Scenario
	for f in scenario.factions:
		if f.name == "Earthforce":
			f.starting_rank = "Admiral"
	assert_true("starting rank 'Admiral'" in "; ".join(ScenarioLoader.validate(scenario, Content.registry)))


# The Starfury and the list -----------------------------------------------------

func test_the_list_is_the_assigned_starfury_alone() -> void:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())  # Someone to tell.
	var who := galaxy.spawns.enter_world(b5, "Ann", earthforce, multiplayer.get_unique_id(),
			(players.get_node("Ann") as Player).player_id)
	var rows := _rows(b5, who)
	assert_eq(rows.size(), 1)
	assert_eq(rows[0].content_id, String(STARFURY))
	assert_true(rows[0].assigned)
	assert_eq(_assigned(b5, who).size(), 1)
	assert_string_contains(b5.comms.reply, "is assigned to you")


func test_two_players_at_one_base_get_one_each() -> void:
	var ann := _join(b5, 7)
	var bob := _join(b5, 8)
	assert_ne(_rows(b5, ann)[0].id, _rows(b5, bob)[0].id)


func test_other_factions_lists_stay_as_they_are() -> void:
	var who := _join(b5, 7, galaxy.factions.find_by_name("Earth Alliance"))
	assert_eq(_rows(b5, who).size(), _stored(b5).size(), "every ship")
	assert_eq(_assigned(b5, who).size(), 0)


func test_the_server_refuses_a_launch_in_any_other_ship() -> void:
	var who := _join(b5)
	var before := _stored(b5).size()
	ShipStorage.number_stored([b5] as Array[SpaceObject], galaxy.ids)
	assert_gt(before, 30)
	for r in _stored(b5):
		if not r in _assigned(b5, who):
			assert_eq(ShipLaunch.launch(b5, who, galaxy.ids, r.object_id), "not assigned to you")
			assert_eq(ShipLaunch.launch_player(b5, 7, galaxy.ids, r.object_id), "not assigned to you")
	assert_eq(_stored(b5).size(), before)
	assert_eq(ShipLaunch.launch_player(b5, 7, galaxy.ids, 987654), "no such ship aboard")


func test_a_ship_of_their_own_is_listed_too() -> void:
	var who := _join(b5)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(who), 1_000_000, "test")
	assert_eq(ShipSales.buy(b5, who, SHUTTLE, false), "")
	assert_eq(_rows(b5, who).size(), 2)


func test_it_is_still_theirs_docked_at_another_base() -> void:
	var who := _join(hyperion)
	var id := who.pilot_id
	var ship := _launch(hyperion, who)
	var ship_id := ship.ship_id
	assert_true(DockingPolicy.bring_aboard(b5, ship))
	who = galaxy.zones.character_by_pilot_id(id)
	assert_eq(who.current_ship, b5)
	assert_eq(AssignedFighter.ensure(b5, who), "")
	assert_eq(_rows(b5, who).map(func(r: Dictionary) -> int: return r.id), [ship_id])


func test_a_lost_starfury_is_followed_by_another_for_the_same_pilot() -> void:
	var who := _join(b5)
	var id := who.pilot_id
	var ship := _launch(b5, who)
	var lost := ship.ship_id
	ship.destroy()
	await wait_process_frames(2)
	who = galaxy.zones.character_by_pilot_id(id)
	assert_not_null(who, "a respawn keeps the pilot ID")
	if who == null:
		return
	assert_eq(who.rank_name(), "Crewman")
	var base := who.current_ship
	assert_eq(AssignedFighter.ensure(base, who), "")
	assert_eq(_assigned(base, who).size(), 1)
	assert_ne(_assigned(base, who)[0].object_id, lost)


func test_a_player_with_a_new_pilot_id_is_given_the_old_ones() -> void:
	var who := _join(hyperion)
	var ship_id: int = _assigned(hyperion, who)[0].object_id
	_strip(b5)
	hyperion.get_node("Crew").remove_child(who)  # Dead.
	who.free()
	var again := _join(hyperion)
	assert_eq(_assigned(hyperion, again).map(func(r: ObjectRecord) -> int: return r.object_id), [ship_id])


func test_one_left_at_another_base_is_the_next_players_there() -> void:
	_join(hyperion, 7)  # Its spare one.
	var who := _join(hyperion, 8)  # Sent from Babylon 5.
	var left: ObjectRecord = _assigned(hyperion, who)[0]
	var data := who.serialize()
	hyperion.get_node("Crew").remove_passenger(who)
	who.free()
	assert_eq(AssignedFighter.ensure(b5, b5.spawn_crew(data)), "")
	assert_eq(left.ownership.assigned_pilot_id, 0)
	assert_eq(left.ownership.home_id, hyperion.ship_id)
	assert_eq(_assigned(hyperion, _join(hyperion, 9)), [left])


# NPC pilots, and none left -------------------------------------------------------

func test_a_second_player_on_the_hyperion_leaves_its_pilots_theirs() -> void:
	assert_eq(_starfuries(hyperion), 4)
	var npcs := CommanderReinforce.wing_aboard(hyperion).size()
	assert_eq(npcs, 3)
	_join(hyperion, 7)
	var at_b5 := _starfuries(b5)
	var second := _join(hyperion, 8)
	assert_eq(_starfuries(hyperion), 5, "one was sent over")
	assert_eq(_starfuries(b5), at_b5 - 1, "from Babylon 5")
	assert_eq(_assigned(hyperion, second)[0].ownership.home_id, b5.ship_id, "which replaces it")
	assert_eq(CommanderReinforce.pilots_aboard(hyperion).size(), npcs, "a fighter for each NPC still")
	assert_eq(_launch(hyperion, second).ownership.home_id, b5.ship_id)


func test_an_npc_pilots_goes_to_a_player_when_no_base_has_one_to_spare() -> void:
	_strip(b5)
	_join(hyperion, 7)
	var second := _join(hyperion, 8)
	assert_eq(_assigned(hyperion, second).size(), 1)
	assert_eq(CommanderReinforce.pilots_aboard(hyperion).size(), 2, "the commander counts one fewer")


func test_an_away_players_goes_before_an_npc_pilots() -> void:
	_strip(b5)
	var away := _join(hyperion, 7)
	away.pilot_disconnected()
	var second := _join(hyperion, 8)
	assert_eq(_assigned(hyperion, away).size(), 0)
	assert_eq(_assigned(hyperion, second).size(), 1)
	away.pilot_rejoined(PEER)
	assert_eq(AssignedFighter.ensure(hyperion, away), "", "back, they are given another")


func test_with_none_left_they_are_told_why_and_when() -> void:
	_strip(b5)
	_strip(hyperion)
	var who := _join(hyperion)
	assert_eq(_rows(hyperion, who).size(), 0)
	assert_string_contains(AssignedFighter.ensure(hyperion, who), "No Aurora Starfury is free for you aboard EASS Hyperion")
	assert_string_contains(ShipLaunch.launch_player(hyperion, 7, galaxy.ids), "No Aurora Starfury is free")
	var hangar := ShipStorage.all_of(hyperion)[0]
	var next := ObjectRecord.Replacement.new()
	next.content_id = STARFURY
	next.faction_id = earthforce.faction_id
	hangar._replacing.append(next)
	assert_string_contains(AssignedFighter.ensure(hyperion, who), "waits for EASS Hyperion to pay")
	next.paid = true
	next.elapsed = 300.0
	assert_string_contains(AssignedFighter.ensure(hyperion, who), "in about 5 min")
	hangar.arrive(next)
	assert_eq(AssignedFighter.ensure(hyperion, who), "")
	assert_eq(_rows(hyperion, who).size(), 1, "theirs as it arrives")


func test_the_ready_room_shows_why_it_is_empty() -> void:
	_strip(b5)
	_strip(hyperion)
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())
	galaxy.spawns.enter_world(hyperion, "Ann", earthforce, multiplayer.get_unique_id(),
			(players.get_node("Ann") as Player).player_id)
	var hud: Control = preload("res://ui/capital/capital_ui.tscn").instantiate()
	hud.bind_console(hyperion.ready_room())
	add_child_autofree(hud)
	await wait_process_frames(1)  # The ask is deferred.
	var note := hud.find_child("Note", true, false) as Label
	assert_true(note.visible)
	assert_string_contains(note.text, "No Aurora Starfury is free")
	assert_true((hud.get_node("Launch") as Button).disabled)


func test_the_hyperion_can_pay_for_its_losses() -> void:
	assert_true(galaxy.state.economy.ledger.account(Account.Owner.STATION, hyperion.ship_id,
			Account.FUND_OPERATING).balance > HangarUpkeep.replacement_price(STARFURY))


# Where they start ----------------------------------------------------------------

func test_earthforce_starts_at_babylon_5_or_the_hyperion() -> void:
	var offered := []
	for places: Array in galaxy.spawns.spawn_points(earthforce).values():
		offered.append_array(places)
	offered.sort()
	var wanted := [String(b5.name), String(hyperion.name)]
	wanted.sort()
	assert_eq(offered, wanted)


func test_random_is_one_of_the_places_offered_with_a_fighter_to_spare() -> void:
	var seen := {}
	for i in 40:
		seen[galaxy.spawns.random_spawn_point(earthforce)[1]] = true
	assert_eq(seen.size(), 2, "either")
	_join(hyperion)  # Its one spare Starfury.
	for i in 20:
		assert_eq(galaxy.spawns.random_spawn_point(earthforce)[1], String(b5.name))
	b5.get_node("Crew").max_crew = 0
	assert_eq(galaxy.spawns.random_spawn_point(earthforce)[1], String(hyperion.name), "not a full one")


func test_the_join_screen_offers_a_military_random_first() -> void:
	var menu: Control = preload("res://ui/join_game/join_game.tscn").instantiate()
	add_child_autofree(menu)
	menu.build_faction_menu(galaxy.factions)
	menu.tabs.current_tab = menu.Tab.ADVANCED
	for title: String in ["Earthforce", "Earth Alliance"]:
		var item: TreeItem = menu.faction_tree.get_root()
		while item.get_text(0) != title:
			item = item.get_next_in_tree()
		item.select(0)
		menu.show_spawn(title, galaxy.spawns.spawn_points(galaxy.factions.find_by_name(title)))
		var first: TreeItem = menu.spawn_tree.get_root().get_first_child()
		assert_eq(first.get_text(0) == "Random", title == "Earthforce", title)
	menu.show_spawn("Earth Alliance", {"sol": ["A"]})
	assert_true(menu.get_node("JoinFactionButton").disabled, "nothing picked for the others")


func test_random_is_sent_as_the_servers_pick() -> void:
	var menu: Control = preload("res://ui/join_game/join_game.tscn").instantiate()
	add_child_autofree(menu)
	menu.build_faction_menu(galaxy.factions)
	menu.tabs.current_tab = menu.Tab.ADVANCED
	var item: TreeItem = menu.faction_tree.get_root()
	while item.get_text(0) != "Earthforce":
		item = item.get_next_in_tree()
	item.select(0)
	menu.show_spawn("Earthforce", galaxy.spawns.spawn_points(earthforce))
	assert_false(menu.get_node("JoinFactionButton").disabled)
	watch_signals(menu)
	menu._on_join_faction_button_pressed()
	assert_signal_emitted_with_parameters(menu, "request_spawn", ["Earthforce", "", SpawnService.RANDOM, ""])


func test_a_random_request_spawns_the_player_with_a_starfury() -> void:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())
	galaxy.spawns.request_spawn("Earthforce", "", SpawnService.RANDOM)
	var who := galaxy.zones.player_character((players.get_node("Ann") as Player).player_id)
	assert_not_null(who)
	if who:
		assert_has([b5, hyperion], who.current_ship)
		assert_eq(_assigned(who.current_ship, who).size(), 1)


# Saves -----------------------------------------------------------------------------

## The world saved and continued.
func _continued() -> Galaxy:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 5000, null, galaxy.saver.journal), OK)
	remove_child(galaxy)
	galaxy.free()
	var next := _galaxy()
	assert_true(next.continue_world(WorldSave.load_from(store)))
	store.close()
	galaxy = next
	_find(next)
	return next


func test_a_continued_world_keeps_the_assignment() -> void:
	var who := _join(b5)
	var id := who.pilot_id
	var ship_id: int = _assigned(b5, who)[0].object_id
	_continued()
	assert_true(earthforce.military, "from the scenario, not the save")
	assert_eq(earthforce.starting_rank_index(), 0)
	who = galaxy.zones.character_by_pilot_id(id)
	assert_not_null(who)
	if who:
		assert_eq(_assigned(b5, who).map(func(r: ObjectRecord) -> int: return r.object_id), [ship_id])


func test_one_from_a_save_before_this_is_given_a_starfury() -> void:
	var who := _join(b5)
	who.rank = 0
	_assigned(b5, who)[0].ownership.assigned_pilot_id = 0
	var id := who.pilot_id
	_continued()
	who = galaxy.zones.character_by_pilot_id(id)
	assert_not_null(who)
	if who:
		who.pilot_rejoined(PEER)
		assert_eq(AssignedFighter.ensure(b5, who), "")
		assert_eq(_rows(b5, who).size(), 1)
