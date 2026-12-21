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
	market.apply_state({&"b5:water": [13, 50, 50, 100], &"b5:foodstuffs": [72, 0, 40, 40]})
	purse = autofree(Purse.new(null))
	purse.receive({"money": 1234, "budget": -1, "cargo": {&"b5:water": 5}, "capacity": 30.0})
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
	market.apply_state({&"b5:water": [14, 40, 60, 100], &"b5:foodstuffs": [72, 0, 40, 40]})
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
			[market, &"b5:water", 10, false, market.quote_buy(&"b5:water", 10), false])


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
	purse.budget = 500
	_show()
	assert_eq(screen._payer.item_count, 2)
	assert_eq(screen._payer.get_item_text(1), "Babylon 5: up to 500 cr")
	screen._payer.select(1)
	purse.budget = -1
	_show()
	assert_eq(screen._payer.selected, 0, "back to their own when it may no longer pay")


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
