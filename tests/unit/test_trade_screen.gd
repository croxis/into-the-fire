extends GutTest
## The trade screen (#31, #96) and the balance on the HUD: what they show from what the
## server sent, and what pressing Buy asks for. Opening it: test_trade_console.gd.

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
			"yours": {&"b5:water": 5}, "share": 10, "cut": 25,
			"lots": {"yours": {&"b5:water": [[5, 40, CargoLot.Payer.PLAYER, 1]]}, "factions": {}}})
	screen = TradeScreen.new()
	autofree(screen.opener)  # HudLayer's to add; nobody does here.
	add_child_autofree(screen)


func _show(at_helm := true) -> void:
	screen.refresh(market, purse, me, at_helm)


## Picks [param id], and [param count] of it (0: leaves the amount).
func _pick(id: StringName, count := 0) -> void:
	screen._pick_good(id)
	_show()
	if count > 0:
		screen.set_amount(count)
		_show()


func _join_faction() -> void:
	me = autofree(load("res://characters/character.tscn").instantiate())
	var registry := FactionRegistry.new()
	me.faction_registry = registry
	me.faction_id = registry.create("Babylon 5").faction_id


## What a sale would bring, as shown: "what credits" a line.
func _sale() -> Array:
	var out := []
	var cells := screen._sale.get_children().filter(func(c: Control) -> bool: return c.visible)
	for i in range(0, cells.size(), 2):
		out.append("%s: %s" % [cells[i].text, cells[i + 1].text])
	return out


func test_hidden_until_there_is_a_market() -> void:
	assert_false(screen.visible)
	_show()
	assert_true(screen.visible)
	screen.refresh(null, purse, me)
	assert_false(screen.visible)


func test_the_list_has_only_price_and_what_is_aboard() -> void:
	_show()
	var water: Dictionary = screen._rows[&"b5:water"]
	assert_eq([water.price.text, water.aboard.text], ["13", "5"])
	assert_eq(screen._rows[&"b5:foodstuffs"].aboard.text, "")
	assert_eq(screen._hold_label.text, "Hold: 5.0 of 30.0 m³")
	market.apply_state({&"b5:water": [14, 40, 60, 100, 40], &"b5:foodstuffs": [72, 0, 40, 40, 0]})
	_show()
	assert_eq(water.price.text, str(market.price(&"b5:water")), "the same row, brought up to date")


func test_it_starts_with_a_good_that_is_aboard_and_all_of_it_to_sell() -> void:
	_show()
	assert_eq(screen._good, &"b5:water", "not foodstuffs, the first")
	assert_eq(screen._amount_edit.text, "5")
	_pick(&"b5:foodstuffs")
	assert_eq(screen._amount_edit.text, "1", "none aboard")
	assert_eq(screen._good_name.text, "Foodstuffs")


func test_the_details_say_stock_who_paid_and_what_a_sale_brings() -> void:
	_join_faction()
	_show()
	assert_eq(screen._stock.text, "50 in stock. Io Trade Station still buys 50.")
	assert_eq(screen._aboard.text, "Aboard: 5, yours. You paid 40 cr (8 each).")
	var worth := market.quote_sell(&"b5:water", 5)
	var share := (worth - 40) / 10
	assert_gt(share, 0)
	assert_eq(_sale(), ["If you sell 5: %d" % worth, "You paid: −40", "Profit: %d" % (worth - 40),
			"Babylon 5 takes 10%% of the profit: −%d" % share, "You get: %d cr" % (worth - share)])


func test_a_leader_who_changes_the_share_changes_what_it_says() -> void:
	_join_faction()
	purse.share = 50
	_show()
	assert_true(_sale()[3].begins_with("Babylon 5 takes 50% of the profit"))


func test_the_factions_cargo_says_what_the_seller_gets() -> void:
	_join_faction()
	purse.receive({"money": 900, "budget": -1, "cargo_budget": 100, "cargo": {&"b5:water": 5}, "capacity": 30.0,
			"yours": {}, "factions": {&"b5:water": 5}, "share": 10, "cut": 25,
			"lots": {"yours": {}, "factions": {&"b5:water": [[5, 20, CargoLot.Payer.FACTION, me.faction_id]]}}})
	_show()
	assert_eq(screen._why.text, "Can't sell: that is Babylon 5's. Pay from: Babylon 5.")
	assert_eq(_sale(), [])
	screen._payer.select(1)
	_show()
	var worth := market.quote_sell(&"b5:water", 5)
	assert_eq(_sale(), ["If you sell 5: %d" % worth, "Babylon 5 paid: −20", "Profit: %d" % (worth - 20),
			"You get 25%% of the profit: %d cr" % ((worth - 20) / 4)])


func test_loot_cost_nothing() -> void:
	purse.lots = {"yours": {&"b5:water": [[5, 0, CargoLot.Payer.PLAYER, 1]]}}
	_show()
	assert_eq(screen._aboard.text, "Aboard: 5, yours. It cost nothing.")


func test_buttons_follow_what_can_be_traded() -> void:
	_show()
	assert_false(screen._buy.disabled)
	assert_false(screen._sell.disabled)
	_pick(&"b5:foodstuffs")
	assert_true(screen._buy.disabled)
	assert_true(screen._sell.disabled)
	assert_eq(screen._why.text, "Can't buy: none in stock.")
	_pick(&"b5:water", 25)
	assert_false(screen._buy.disabled, "room for 25")
	assert_true(screen._sell.disabled, "5 aboard")
	assert_eq(screen._why.text, "Can't sell: only 5 of it is yours to sell this way.")
	purse.money = 10
	_show()
	assert_true(screen._buy.disabled, "too dear")
	assert_string_contains(screen._why.text, "and you have 10")


func test_max_buys_what_fits_and_can_be_paid() -> void:
	_show()
	screen.set_amount(screen._most_affordable())
	assert_eq(screen._amount, 25, "room for 25")
	purse.money = market.quote_buy(&"b5:water", 7)
	_show()
	assert_eq(screen._most_affordable(), 7)
	purse.money = market.quote_buy(&"b5:water", 7) - 1
	_show()
	assert_eq(screen._most_affordable(), 6)


func test_the_amount_steps_and_stays_in_range() -> void:
	_pick(&"b5:water", 1)
	screen.change_amount(10)
	assert_eq(screen._amount, 10, "from one straight to ten")
	screen.change_amount(10)
	assert_eq(screen._amount, 20)
	screen.change_amount(10)
	assert_eq(screen._amount, 25, "all that fit")
	screen.change_amount(-100)
	assert_eq(screen._amount, 1)


func test_buying_asks_the_server_with_the_total_shown() -> void:
	screen.trade_requested.disconnect(screen.trade_requested.get_connections()[0].callable)
	watch_signals(screen)
	_pick(&"b5:water", 10)
	screen._buy.pressed.emit()
	assert_signal_emitted_with_parameters(screen, "trade_requested",
			[market, &"b5:water", 10, false, market.quote_buy(&"b5:water", 10), false, 0])


func test_an_amount_typed_counts_without_pressing_enter() -> void:
	_show()
	screen._amount_edit.text = "12"
	screen._amount_edit.text_changed.emit("12")
	assert_eq(screen._amount, 12)
	_show()
	assert_eq(screen._amount, 12, "kept as it is brought up to date")


func test_a_faction_budget_can_pay_only_where_allowed() -> void:
	_show()
	assert_eq(screen._payer.item_count, 1, "only their own")
	_join_faction()
	purse.cargo_budget = 500
	_show()
	assert_eq(screen._payer.item_count, 2)
	assert_eq(screen._payer.get_item_text(1), "Babylon 5: up to 500 cr")
	screen._payer.select(1)
	purse.cargo_budget = -1
	_show()
	assert_eq(screen._payer.selected, 0, "back to their own when it may no longer pay")


func test_only_the_cargo_of_whoever_is_picked_is_sold() -> void:
	_join_faction()
	purse.cargo = {&"b5:water": 9}
	purse.factions = {&"b5:water": 3}  # May sell it, though not buy with its money.
	_show()
	assert_eq(screen._rows[&"b5:water"].aboard.text, "9")
	assert_eq(screen._aboard.text, "Aboard: 5, yours. You paid 40 cr (8 each).\nAboard: 3, Babylon 5's.\n"
			+ "Aboard: 1, somebody else's.")
	assert_false(screen._sell.disabled)
	assert_eq(screen._help.text, "Whoever pays for cargo gets the money when it's sold. "
			+ "Trade with your own money and your faction takes 10% of the profit. "
			+ "Trade with your faction's money and you get 25% of the profit.")
	screen._payer.select(1)
	_show()
	assert_eq(screen._amount, 3, "all of theirs")
	assert_false(screen._sell.disabled)
	assert_true(screen._buy.disabled, "nor may they spend its money")
	assert_eq(screen._why.text, "Can't buy: you may not spend Babylon 5's money.")


## The network version did not change with #97 or #96, so an older server may be on the other end.
func test_a_server_that_does_not_say_whose_cargo_it_is_can_still_be_sold_to() -> void:
	purse.receive({"money": 1234, "budget": 60, "cargo": {&"b5:water": 5}, "capacity": 30.0})
	_show()
	assert_eq(screen._aboard.text, "Aboard: 5.", "not whose, or what it cost")
	assert_eq(_sale(), [])
	assert_false(screen._sell.disabled)
	assert_eq(purse.cargo_budget, 60, "its only limit")
	assert_eq(screen._help.text, "", "it shares no profit")
	purse.receive({"money": 1234, "budget": -1, "cargo": {}, "capacity": 0.0, "holds": [{"id": 12,
			"content_id": "b5:ea_shuttle_cargo", "hangar": "Main Hangar", "cargo": {&"b5:water": 40}, "capacity": 1000.0}]})
	_show(false)
	assert_eq(screen._rows[&"b5:water"].aboard.text, "40")


func test_the_answer_is_shown() -> void:
	_show()
	market.trade_answered.emit("only 3 in stock")
	assert_eq(screen._answer.text, "Refused: only 3 in stock")
	screen._selling = true
	market.trade_answered.emit("")
	assert_eq(screen._answer.text, "Sold")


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
	_show(false)
	assert_true(screen._hold_row.visible)
	assert_eq(screen._hold_pick.item_count, 2)
	assert_eq(screen._hold_pick.get_item_text(0), "Ea Shuttle Cargo  #12  (Main Hangar)")
	assert_eq(screen._hold_label.text, "Hold: 40.0 of 1000.0 m³")
	assert_eq(screen._rows[&"b5:water"].aboard.text, "40")
	assert_eq(screen._amount, 40)
	screen._hold_pick.select(1)
	_show(false)
	assert_eq(screen._rows[&"b5:water"].aboard.text, "", "the second shuttle's, empty")
	assert_eq(screen._amount, 1)


func test_with_no_ship_to_load_it_says_so() -> void:
	purse.receive({"money": 1234, "budget": -1, "cargo": {}, "capacity": 0.0})
	_show(false)
	assert_true(screen.visible, "they sat down to look")
	assert_eq(screen._hold_label.text, "No ship here that you can load")
	assert_true(screen._buy.disabled)


func test_selling_from_a_stored_hold_names_the_ship() -> void:
	screen.trade_requested.disconnect(screen.trade_requested.get_connections()[0].callable)
	watch_signals(screen)
	_stored_holds()
	_show(false)
	screen.set_amount(10)
	_show(false)
	screen._sell.pressed.emit()
	assert_signal_emitted_with_parameters(screen, "trade_requested",
			[market, &"b5:water", 10, true, market.quote_sell(&"b5:water", 10), false, 12])


func test_the_hold_picked_stays_picked_when_the_list_changes() -> void:
	_stored_holds()
	_show(false)
	screen._hold_pick.select(1)
	purse.holds = [purse.holds[1]]  # The first launched.
	_show(false)
	assert_eq(screen._craft_id(), 15)
	purse.holds = []
	_show(false)
	assert_eq(screen._craft_id(), 0, "none left")


func test_only_the_row_selected_is_marked() -> void:
	_show()
	for id: StringName in screen._rows:
		screen._pick_good(id)  # As the focus does, moved with keys or a pad.
		var marked := screen._rows.keys().filter(func(other: StringName) -> bool:
				return (screen._rows[other].button as Button).button_pressed)
		assert_eq(marked, [id])


## A window run found it: the row beside the button pressed got the focus, and so was selected.
func test_moving_off_the_buttons_never_picks_another_good() -> void:
	_show()
	for id: StringName in screen._rows:
		screen._pick_good(id)
		for button: Button in [screen._buy, screen._minus]:
			assert_eq(button.find_valid_focus_neighbor(SIDE_LEFT), screen._rows[id].button)
		for button: Button in [screen._buy, screen._sell]:
			assert_eq(button.find_valid_focus_neighbor(SIDE_BOTTOM), button)


func test_opened_again_the_amount_starts_afresh() -> void:
	_show()
	_pick(&"b5:water", 2)
	screen.refresh(null, purse, me)
	_show()
	assert_eq(screen._amount, 5, "all there is to sell")
