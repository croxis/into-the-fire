extends GutTest
## Opening the trade screen (#96): at a Trade console aboard a station or the Raider carrier,
## or with the Trade button or key at a docked ship's helm. Never by itself.

const DECK := Vector2i(1920, 1200)  # A Steam Deck's 1280x800, as the HUD is laid out on it.

var galaxy: Galaxy
var sol: System
var io: Ship
var ship: Ship
var pilot: Character
var screen: TradeScreen
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	sol = galaxy.zones.system_for_content(&"b5:sol_system")
	io = sol.get_node("ships/Io Trade Station")
	ship = sol.get_node("ships/EAS Tradewind")
	screen = galaxy.hud.get_node("TradeScreen") as TradeScreen


func after_each() -> void:
	LocalGameManager.player_id = _was_player
	NetworkTime._tick = 0


func _enter(aboard: Ship) -> void:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Trader", "pw", 1)  # Peer 1: this machine.
	LocalGameManager.player_id = players.find_player_by_netid(1).player_id
	pilot = galaxy.spawns.enter_world(aboard, "Trader", io.faction, 1, LocalGameManager.player_id)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(pilot), 100_000, "test money")


## At the helm of the freighter, which the Testbox starts docked at Io.
func _dock_freighter() -> void:
	_enter(ship)
	assert_eq((ship.get_node("Consoles/Helm") as Console).take(pilot), "")
	assert_eq(Market.open_to(pilot), io.get_component(Market))
	galaxy.purse.receive(galaxy.purse.purse_of(pilot))


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	screen._input(event)


func test_whatever_has_a_market_has_a_trade_console_for_anybody() -> void:
	for id: StringName in [&"b5:babylon_5", &"b5:ea_trade_station", &"b5:raider_carrier"]:
		var there: Ship = autofree(Content.instantiate(id))
		assert_not_null(there.get_component(Market), id)
		var console := TradeScreen.console_of(there)
		assert_not_null(console, id)
		if console:
			assert_eq([console.seats, console.npc_fill, console.get_capability(TradeCapability).is_public()],
					[0, false, true], id)


func test_aboard_it_opens_at_the_trade_console_and_closing_leads_back_to_launch() -> void:
	_enter(io)
	io.ready_room().take(pilot)
	screen.update()
	assert_false(screen.visible, "never by itself")
	_press(&"trade")
	assert_eq(pilot.current_console, io.get_node("Consoles/Trade"))
	screen.update()
	assert_true(screen.visible)
	assert_false(screen.opener.visible, "that is the helm's")
	screen._close.pressed.emit()
	assert_eq(pilot.current_console, io.ready_room())
	screen.update()
	assert_false(screen.visible)


func test_a_docked_pilot_opens_it_with_the_button_or_the_key() -> void:
	_dock_freighter()
	screen.update()
	assert_false(screen.visible, "never by itself")
	assert_true(screen.opener.visible)
	assert_eq(screen.opener.text, "Trade with Io Trade Station  B")
	screen.opener.pressed.emit()
	assert_true(screen.visible)
	assert_false(screen.opener.visible)
	assert_eq(pilot.current_console, ship.get_node("Consoles/Helm"), "still at the helm")
	_press(&"trade")
	assert_false(screen.visible)


func test_undocking_shuts_it_for_good() -> void:
	_dock_freighter()
	screen.toggle()
	assert_true(screen.visible)
	assert_eq(ship.docking.depart(), "")
	screen.update()
	assert_false(screen.visible)
	assert_false(screen._open, "docked again, it waits to be opened")
	assert_false(screen.opener.visible)
	_press(&"trade")
	assert_false(screen.visible, "nothing to trade with out here")


func test_the_target_keys_change_the_amount_only_while_it_is_open() -> void:
	_dock_freighter()
	_press(&"target_next")
	assert_eq(screen._amount, 1)
	screen.toggle()
	_press(&"target_next")
	assert_eq(screen._amount, 10)
	_press(&"target_prev")
	assert_eq(screen._amount, 1)


func test_the_keys_are_the_players_own_on_the_device_in_hand() -> void:
	_dock_freighter()
	screen.toggle()
	assert_string_contains(screen._keys.text, "B: close")
	assert_string_contains(screen._keys.text, "T: 10 more")
	var was := InputMap.action_get_events(&"trade")
	InputMap.action_erase_events(&"trade")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	InputMap.action_add_event(&"trade", key)
	screen.update()
	assert_string_contains(screen._keys.text, "J: close")
	InputMap.action_erase_events(&"trade")
	for event in was:
		InputMap.action_add_event(&"trade", event)


func test_a_trade_at_the_docked_helm_goes_into_that_ships_hold() -> void:
	_dock_freighter()
	screen.toggle()
	var good := screen._good
	var had := ship.cargo.units(good)
	screen.set_amount(3)
	screen.update()
	screen._buy.pressed.emit()
	assert_eq(screen._answer.text, "Bought")
	assert_eq(ship.cargo.units(good), had + 3)


func test_it_fits_a_steam_deck_clear_of_the_console_list() -> void:
	var view := SubViewport.new()
	view.size = DECK
	add_child_autofree(view)
	var hud := HudLayer.new()
	view.add_child(hud)
	_enter(io)
	(io.get_node("Consoles/Trade") as Console).take(pilot)
	var consoles := hud.find_child("ConsolePanel", true, false) as ConsolePanel
	consoles.refresh(pilot)
	var shown := hud.get_node("TradeScreen") as TradeScreen
	shown.refresh(Market.aboard(pilot), galaxy.purse, pilot, false)
	shown._show_sale({"sale": 12345, "reward": 500, "paid": 2, "profit": 3, "taken": 4, "get": 5},
			"Interplanetary Expeditions", galaxy.purse)
	shown._why.visible = true
	shown._why.text = "Can't buy: it costs 12,009, and you may spend 5,000 of Interplanetary Expeditions's money."
	await wait_process_frames(3)  # Laid out.
	assert_eq(shown.size.x, TradeScreen.WIDTH, "no line widens it")
	var rect := shown.get_global_rect()
	assert_true(Rect2(Vector2.ZERO, DECK).encloses(rect), "on screen: %s" % rect)
	assert_almost_eq(rect.get_center().x, DECK.x / 2.0, 1.0)
	assert_false(rect.intersects(consoles.get_global_rect()), "clear of the console list")


func test_the_ready_room_says_how_to_trade() -> void:
	_enter(io)
	io.ready_room().take(pilot)
	assert_eq(HelpTopics.moment_of(pilot, galaxy), HelpTopics.Moment.MARKET)
	var rows: Array = HelpTopics.content(HelpTopics.Moment.MARKET, galaxy.hud.help.progress, InputHints.KEYBOARD,
			ControllerLayouts.XBOX).rows
	assert_eq(rows.map(func(r: Dictionary) -> StringName: return r.control), [&"trade"])


## A window run found it (2026-12-28): the Sandbox's new traders were refused with "needs rank
## Crewman", their Trainee being on no ladder but their company's.
func test_a_companys_trainee_may_use_the_consoles_for_anybody() -> void:
	_enter(io)
	var company := galaxy.factions.find_by_name("Interplanetary Expeditions")
	assert_eq(company.top_faction, io.faction.top_faction)
	sol.players_use_any_console = false  # The Testbox waives ranks; the Sandbox doesn't.
	io.faction.ranks = PackedStringArray(["Crewman", "Ensign"])
	company.ranks = PackedStringArray(["Trainee", "Pilot"])
	pilot.faction_id = company.faction_id
	pilot.rank = 0
	for path: String in ["Consoles/Trade", "Consoles/ShipVendor", "Consoles/ReadyRoom"]:
		assert_eq((io.get_node(path) as Console).refusal(pilot), "", path)
	assert_string_contains((io.get_node("Consoles/StationCommand") as Console).refusal(pilot), "needs rank")


func test_at_a_docked_helm_the_button_is_clear_of_launch_and_the_screen_over_the_helm() -> void:
	var view := SubViewport.new()
	view.size = DECK
	add_child_autofree(view)
	var hud := HudLayer.new()
	view.add_child(hud)
	_dock_freighter()
	var helm := ship.get_node("Consoles/Helm") as Console
	hud.show_passenger(ship, func() -> void: pass)
	hud.show_console(helm, helm.hud_scene)
	var shown := hud.get_node("TradeScreen") as TradeScreen
	assert_gt(shown.get_index(), hud.console_hud.get_index(), "drawn over the helm's gauges")
	assert_gt(shown.get_index(), hud.passenger.get_index())
	shown.opener.text = TradeScreen.opener_text(io.get_component(Market)) + "  B"
	shown.opener.visible = true
	await wait_process_frames(3)  # Laid out.
	var button := shown.opener.get_global_rect()
	var launch := (hud.passenger.find_child("Launch", true, false) as Control).get_global_rect()
	assert_true(Rect2(Vector2.ZERO, DECK).encloses(button), "on screen: %s" % button)
	assert_false(button.intersects(launch), "%s clear of Launch %s" % [button, launch])


## As in an arena, whose stations have a market that trades nothing.
func test_where_nothing_is_traded_the_key_does_nothing_and_the_console_says_so() -> void:
	_enter(io)
	io.ready_room().take(pilot)
	var market := io.get_component(Market) as Market
	assert_true(TradeScreen.may_go_to_console(pilot))
	for id in market.goods():
		market.hold.set_target(id, 0)
	assert_eq(market.goods(), [] as Array[StringName])
	assert_false(TradeScreen.may_go_to_console(pilot))
	(io.get_node("Consoles/Trade") as Console).take(pilot)
	screen.update()
	assert_true(screen.visible, "taken from the console list")
	assert_eq(screen._hold_label.text, "Nothing is traded here.")
	assert_false(screen._help.visible)
