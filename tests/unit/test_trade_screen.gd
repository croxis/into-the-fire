extends GutTest
## The docked trade screen and the balance on the HUD (economy slice 3, #31):
## what they show from what the server sent, and what pressing Buy asks for.

var screen: TradeScreen
var market: Market
var purse: Purse
var me: Character
var station: SpaceObject


func before_each() -> void:
	me = null
	station = SpaceObject.new()
	station.name = "Io Trade Station"
	market = Market.new()  # No hold: a client's, it shows what it was sent.
	station.add_child(market)
	add_child_autofree(station)
	market.apply_state({&"b5:water": [13, 50, 50, 100, 50], &"b5:foodstuffs": [72, 0, 40, 40, 0]})
	purse = autofree(Purse.new(null))
	purse.receive({"money": 1234, "budget": -1, "cargo": {&"b5:water": 5}, "capacity": 30.0,
			"yours": {&"b5:water": 5}, "share": 10, "cut": 25})
	screen = TradeScreen.new()
	add_child_autofree(screen)


func _show() -> void:
	screen.refresh(market, purse, me)


func test_hidden_until_docked_at_a_market() -> void:
	assert_false(screen.visible)
	_show()
	assert_true(screen.visible)
	screen.refresh(null, purse, me)
	assert_false(screen.visible)


func test_each_good_shows_price_stock_and_what_is_aboard() -> void:
	_show()
	var water: Dictionary = screen._rows[&"b5:water"]
	assert_eq([water.price.text, water.stock.text, water.wanted.text, water.aboard.text], ["13", "50", "50", "5"])
	assert_eq(screen._hold_label.text, "Hold: 5.0 of 30.0 m³")
	market.apply_state({&"b5:water": [14, 40, 60, 100, 40], &"b5:foodstuffs": [72, 0, 40, 40, 0]})
	_show()
	assert_eq(water.stock.text, "40", "the same row, brought up to date")


func test_buttons_follow_what_can_be_traded() -> void:
	_show()
	var food: Dictionary = screen._rows[&"b5:foodstuffs"]
	assert_true(food.buy.disabled, "none in stock")
	assert_true(food.sell.disabled, "none aboard")
	var water: Dictionary = screen._rows[&"b5:water"]
	assert_false(water.buy.disabled)
	assert_false(water.sell.disabled)
	water.amount.value = 25
	_show()
	assert_false(water.buy.disabled, "room for 25")
	assert_true(water.sell.disabled, "5 aboard")
	purse.money = 10
	_show()
	assert_true(water.buy.disabled, "too dear")


func test_buying_asks_the_server_with_the_total_shown() -> void:
	screen.trade_requested.disconnect(screen.trade_requested.get_connections()[0].callable)
	watch_signals(screen)
	_show()
	var water: Dictionary = screen._rows[&"b5:water"]
	water.amount.value = 10
	_show()
	water.buy.pressed.emit()
	assert_signal_emitted_with_parameters(screen, "trade_requested",
			[market, &"b5:water", 10, false, market.quote_buy(&"b5:water", 10), false, 0])


func test_an_amount_typed_counts_without_pressing_enter() -> void:
	_show()
	var amount: SpinBox = screen._rows[&"b5:water"].amount
	amount.get_line_edit().text = "12"
	amount.get_line_edit().text_changed.emit("12")
	await wait_process_frames(2)  # The box reads it deferred.
	assert_eq(int(amount.value), 12)


func test_a_faction_budget_can_pay_only_where_allowed() -> void:
	_show()
	assert_eq(screen._payer.item_count, 1, "only their own")
	me = autofree(load("res://characters/character.tscn").instantiate())
	var registry := FactionRegistry.new()
	me.faction_registry = registry
	me.faction_id = registry.create("Babylon 5").faction_id
	purse.cargo_budget = 500
	_show()
	assert_eq(screen._payer.item_count, 2)
	assert_eq(screen._payer.get_item_text(1), "Babylon 5: up to 500 cr")
	screen._payer.select(1)
	purse.cargo_budget = -1
	_show()
	assert_eq(screen._payer.selected, 0, "back to their own when it may no longer pay")


func test_aboard_counts_the_cargo_of_whoever_is_picked() -> void:
	me = autofree(load("res://characters/character.tscn").instantiate())
	var registry := FactionRegistry.new()
	me.faction_registry = registry
	me.faction_id = registry.create("Babylon 5").faction_id
	purse.cargo = {&"b5:water": 9}
	purse.factions = {&"b5:water": 3}  # May sell it, though not buy with its money.
	_show()
	var water: Dictionary = screen._rows[&"b5:water"]
	assert_eq(water.aboard.text, "5 (+4 not yours)")
	assert_false(water.sell.disabled)
	assert_eq(screen._help.text, "Whoever pays for cargo gets the money when it's sold.\n"
			+ "Trade with your own money and your faction takes 10% of the profit.\n"
			+ "Trade with your faction's money and you get 25% of the profit.")
	screen._payer.select(1)
	water.amount.value = 4
	_show()
	assert_eq(water.aboard.text, "3 (+6 not theirs)")
	assert_true(water.sell.disabled, "3 of theirs")
	assert_true(water.buy.disabled, "nor may they spend its money")


## The network version did not change with #97, so a server from before it may be on the other end.
func test_a_server_that_does_not_say_whose_cargo_it_is_can_still_be_sold_to() -> void:
	purse.receive({"money": 1234, "budget": 60, "cargo": {&"b5:water": 5}, "capacity": 30.0})
	_show()
	assert_eq(screen._rows[&"b5:water"].aboard.text, "5")
	assert_false(screen._rows[&"b5:water"].sell.disabled)
	assert_eq(purse.cargo_budget, 60, "its only limit")
	assert_eq(screen._help.text, "", "it shares no profit")
	purse.receive({"money": 1234, "budget": -1, "cargo": {}, "capacity": 0.0, "holds": [{"id": 12,
			"content_id": "b5:ea_shuttle_cargo", "hangar": "Main Hangar", "cargo": {&"b5:water": 40}, "capacity": 1000.0}]})
	screen.refresh(market, purse, me, false)
	assert_eq(screen._rows[&"b5:water"].aboard.text, "40")


func test_the_answer_is_shown() -> void:
	_show()
	market.trade_answered.emit("only 3 in stock")
	assert_eq(screen._answer.text, "Refused: only 3 in stock")
	market.trade_answered.emit("")
	assert_eq(screen._answer.text, "Done")


func test_credits_are_readable() -> void:
	assert_eq(BalanceLabel.credits(0), "0 cr")
	assert_eq(BalanceLabel.credits(1234), "1,234 cr")
	assert_eq(BalanceLabel.credits(1234567), "1,234,567 cr")


## Aboard a station (hangars #49): the holds of ships kept in its hangars that
## the server says they may use, picked by Hold; at the helm, the ship flown first.
func _stored_holds() -> void:
	purse.receive({"money": 1234, "budget": -1, "cargo": {}, "capacity": 0.0, "holds": [
		{"id": 12, "content_id": "b5:ea_shuttle_cargo", "hangar": "Main Hangar",
				"cargo": {&"b5:water": 40}, "yours": {&"b5:water": 40}, "capacity": 1000.0},
		{"id": 15, "content_id": "b5:ea_shuttle_cargo", "hangar": "Main Hangar", "cargo": {}, "capacity": 1000.0},
	]})


func test_at_the_helm_the_ship_flown_is_the_only_hold_and_hold_is_hidden() -> void:
	_show()
	assert_eq(screen._hold_pick.item_count, 1)
	assert_false(screen._hold_row.visible)


func test_aboard_a_station_it_trades_with_a_stored_ships_hold() -> void:
	_stored_holds()
	screen.refresh(market, purse, me, false)
	assert_true(screen.visible)
	assert_true(screen._hold_row.visible)
	assert_eq(screen._hold_pick.item_count, 2)
	assert_eq(screen._hold_pick.get_item_text(0), "Ea Shuttle Cargo  #12  (Main Hangar)")
	assert_eq(screen._hold_label.text, "Hold: 40.0 of 1000.0 m³")
	assert_eq(screen._rows[&"b5:water"].aboard.text, "40")
	screen._hold_pick.select(1)
	screen.refresh(market, purse, me, false)
	assert_eq(screen._rows[&"b5:water"].aboard.text, "0", "the second shuttle's, empty")


func test_selling_from_a_stored_hold_names_the_ship() -> void:
	screen.trade_requested.disconnect(screen.trade_requested.get_connections()[0].callable)
	watch_signals(screen)
	_stored_holds()
	screen.refresh(market, purse, me, false)
	var water: Dictionary = screen._rows[&"b5:water"]
	water.amount.value = 10
	screen.refresh(market, purse, me, false)
	water.sell.pressed.emit()
	assert_signal_emitted_with_parameters(screen, "trade_requested",
			[market, &"b5:water", 10, true, market.quote_sell(&"b5:water", 10), false, 12])


func test_the_hold_picked_stays_picked_when_the_list_changes() -> void:
	_stored_holds()
	screen.refresh(market, purse, me, false)
	screen._hold_pick.select(1)
	purse.holds = [purse.holds[1]]  # The first launched.
	screen.refresh(market, purse, me, false)
	assert_eq(screen._craft_id(), 15)
	purse.holds = []
	screen.refresh(market, purse, me, false)
	assert_eq(screen._craft_id(), 0, "none left")
