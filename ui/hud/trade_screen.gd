class_name TradeScreen
extends PanelContainer
## Client: trading while docked (economy slice 3, #31; X4 style, owner
## 2026-12-19). Shown to the pilot of a ship held at the dock of a station with
## a market: each good's price, the station's stock, what it still buys and
## what is aboard, with an amount to buy or sell, and whose trade it is ("Pay from"): the
## player's own, or their faction's, where they may spend its money or it has cargo aboard.
## Aboard counts that one's cargo, since only it can be sold that way (#97). Trade, at the
## top, folds it away.
##
## Aboard a station (hangars slice 6, #49) it trades with the hold of a ship
## kept in the station's hangars: it shows when the server has sent any the
## player may use (Purse.holds, theirs alone), and Hold picks which. At the
## helm of a docked ship, that ship's hold comes first ("This ship").
##
## Everything it shows was sent by the server (Market.offers, Galaxy.purse),
## and it only asks: Market.request_trade is checked there. Totals are worked
## out here from the same prices, and sent along, so a price that moved
## meanwhile is refused instead of charged.

const INTERVAL := 0.2

## Buy or Sell was pressed.
signal trade_requested(market: Market, good_id: StringName, count: int, selling: bool, quoted: int,
		for_faction: bool, craft_id: int)

## The server did what was asked last.
signal traded(selling: bool)

var _galaxy: Galaxy
var _selling := false  # What was asked last.
var _since := INTERVAL
var _market: WeakRef
var _rows := {}  # Good ID -> its row's controls.
var _header := Button.new()
var _body := VBoxContainer.new()
var _payer := OptionButton.new()
var _hold_row := HBoxContainer.new()
var _hold_pick := OptionButton.new()
var _hold_ids: Array[int] = []  # Per _hold_pick item: 0 the ship flown, else a stored ship's ID.
var _hold_label := Label.new()
var _help := Label.new()
var _answer := Label.new()
var _grid := GridContainer.new()


func _init() -> void:
	name = "TradeScreen"
	visible = false
	var box := VBoxContainer.new()
	add_child(box)
	_header.focus_mode = Control.FOCUS_NONE  # Keys stay with flying.
	_header.pressed.connect(func() -> void: _body.visible = not _body.visible)
	box.add_child(_header)
	box.add_child(_body)
	var pay := HBoxContainer.new()
	var pay_label := Label.new()
	pay_label.text = "Pay from"
	pay.add_child(pay_label)
	_payer.focus_mode = Control.FOCUS_NONE
	pay.add_child(_payer)
	_body.add_child(pay)
	var hold_title := Label.new()
	hold_title.text = "Hold"
	_hold_row.add_child(hold_title)
	_hold_pick.focus_mode = Control.FOCUS_NONE
	_hold_row.add_child(_hold_pick)
	_body.add_child(_hold_row)
	_body.add_child(_hold_label)
	_grid.columns = 8
	_grid.add_theme_constant_override("h_separation", 16)
	_body.add_child(_grid)
	_help.modulate = Color(1, 1, 1, 0.6)
	_body.add_child(_help)
	_body.add_child(_answer)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	_galaxy = Galaxy.find_for(self)
	trade_requested.connect(func(market: Market, good_id: StringName, count: int, selling: bool,
			quoted: int, for_faction: bool, craft_id: int) -> void:
			market.request_trade.rpc_id(1, good_id, count, selling, quoted, for_faction, craft_id))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var market := Market.open_to(me) if me else null
	if market:
		refresh(market, _galaxy.purse, me)
	elif not _galaxy.purse.holds.is_empty() and may_show_aboard(me):
		refresh(Market.aboard(me), _galaxy.purse, me, false)
	else:
		refresh(null, _galaxy.purse, me)


## Whether [param me], aboard what sells, sees it there: anywhere on a station, but
## on a carrier (#77) in the ready room or on foot, not over a helm's or turret's view.
static func may_show_aboard(me: Character) -> bool:
	if me == null or me.current_ship == null:
		return false
	return me.current_ship.is_station or me.current_console == null \
			or me.current_console.get_capability(HangarCapability) != null


## Shows [param market] to [param me], who has [param purse]; null hides it.
## [param at_helm]: they fly a ship docked there, whose hold is offered first;
## else only the stored ships' holds the server sent (Purse.holds).
func refresh(market: Market, purse: Purse, me: Character, at_helm := true) -> void:
	visible = market != null
	var before: Market = _market.get_ref() if _market else null
	if market != before:
		if before and before.trade_answered.is_connected(_on_answered):
			before.trade_answered.disconnect(_on_answered)
		_market = weakref(market) if market else null
		_answer.text = ""
		_body.visible = true
		if market:
			market.trade_answered.connect(_on_answered)
	if market == null:
		return
	if _rows.keys() != market.goods():
		_build(market)
	_header.text = "Trade with %s" % market.object.name
	var chosen := _show_holds(purse, at_helm)
	_show_payers(purse, me, not (chosen.factions as Dictionary).is_empty())
	_help.text = help_text(purse) if me and me.faction else ""
	var cargo: Dictionary = chosen.cargo
	var sellable: Dictionary = chosen.factions if _for_faction() else chosen.yours
	var capacity: float = chosen.capacity
	var used := 0.0
	for id: StringName in cargo:
		used += cargo[id] * Content.registry.good(id).volume_m3
	var infinite: bool = capacity < 0.0
	_hold_label.text = "This ship has no cargo hold" if capacity == 0.0 \
			else "Hold: %.1f m³ (unlimited)" % used if infinite \
			else "Hold: %.1f of %.1f m³" % [used, capacity]
	for id: StringName in _rows:
		var row: Dictionary = _rows[id]
		var aboard: int = sellable.get(id, 0)
		var others: int = cargo.get(id, 0) - aboard
		var fits := 0x7fffffff if infinite else floori((capacity - used + 1e-6) / Content.registry.good(id).volume_m3)
		row.price.text = str(market.price(id))
		row.stock.text = str(market.stock(id))
		row.wanted.text = str(market.buys_up_to(id))
		row.aboard.text = "%d (+%d not %s)" % [aboard, others, "theirs" if _for_faction() else "yours"] if others > 0 \
				else str(aboard)
		var count := int(row.amount.value)
		var can_buy := mini(market.sells_up_to(id), maxi(fits, 0))
		var can_sell := mini(market.buys_up_to(id), aboard)
		row.amount.max_value = maxi(maxi(can_buy, can_sell), 1)
		# Totals only within what can be traded: a quote counts unit by unit.
		row.buy_total = market.quote_buy(id, count) if count <= can_buy else 0
		row.sell_total = market.quote_sell(id, count) if count <= can_sell else 0
		var funds := purse.cargo_budget if _for_faction() else purse.money
		row.buy.disabled = count > can_buy or row.buy_total > funds
		row.sell.disabled = count > can_sell
		row.buy.text = "Buy" if count > can_buy else "Buy  %d" % row.buy_total
		row.sell.text = "Sell" if count > can_sell else "Sell  %d" % row.sell_total


func _build(market: Market) -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_rows = {}
	for title in ["Good", "Price", "Stock", "Buys", "Aboard", "Amount", "", ""]:
		var label := Label.new()
		label.text = title
		label.modulate = Color(1, 1, 1, 0.6)
		_grid.add_child(label)
	for id in market.goods():
		var row := {"price": Label.new(), "stock": Label.new(), "wanted": Label.new(), "aboard": Label.new(),
				"amount": SpinBox.new(), "buy": Button.new(), "sell": Button.new(), "buy_total": 0, "sell_total": 0}
		var good_name := Label.new()
		good_name.text = Content.registry.good(id).display_name
		_grid.add_child(good_name)
		for key: String in ["price", "stock", "wanted", "aboard"]:
			row[key].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_grid.add_child(row[key])
		row.amount.min_value = 1
		row.amount.update_on_text_changed = true  # Buy takes no focus, so nothing else would commit it.
		_grid.add_child(row.amount)
		for key: String in ["buy", "sell"]:
			row[key].focus_mode = Control.FOCUS_NONE
			row[key].custom_minimum_size.x = 110.0
			row[key].pressed.connect(_ask.bind(id, key == "sell"))
			_grid.add_child(row[key])
		_rows[id] = row


## The rule of trading for oneself and for the faction, with this faction's numbers (owner's
## words, 2026-12-27).
static func help_text(purse: Purse) -> String:
	if purse.share == 0 and purse.cut == 0:
		return ""  # Nothing is shared.
	return ("Whoever pays for cargo gets the money when it's sold.\n"
			+ "Trade with your own money and your faction takes %d%% of the profit.\n" % purse.share
			+ "Trade with your faction's money and you get %d%% of the profit." % purse.cut)


## Their own money, and their faction's where they may spend it or ([param has_cargo]) sell its cargo.
func _show_payers(purse: Purse, me: Character, has_cargo: bool) -> void:
	var names := ["You: %s" % BalanceLabel.credits(purse.money)]
	if me and me.faction and (purse.cargo_budget >= 0 or has_cargo):
		names.append("%s: up to %s" % [me.faction.resource_name, BalanceLabel.credits(maxi(purse.cargo_budget, 0))])
	while _payer.item_count > names.size():
		_payer.remove_item(_payer.item_count - 1)
	while _payer.item_count < names.size():
		_payer.add_item("")
	for i in names.size():
		_payer.set_item_text(i, names[i])
	if _payer.selected < 0:
		_payer.select(0)


## Fills Hold with the holds [param purse] offers (the ship flown first when
## [param at_helm]), keeping the one picked by its ID; hidden while the ship
## flown is the only one. Returns the picked one's {cargo, capacity, yours, factions}.
func _show_holds(purse: Purse, at_helm: bool) -> Dictionary:
	var was := _craft_id()
	var names: Array[String] = []
	var ids: Array[int] = []
	var picks: Array[Dictionary] = []
	if at_helm:
		names.append("This ship")
		ids.append(0)
		picks.append({"cargo": purse.cargo, "capacity": purse.capacity, "yours": purse.yours,
				"factions": purse.factions})
	for row: Dictionary in purse.holds:
		var kind := String(row.content_id).get_slice(":", 1).capitalize()
		names.append("%s  #%d  (%s)" % [kind, int(row.id), row.hangar])
		ids.append(int(row.id))
		picks.append({"cargo": row.cargo, "capacity": float(row.capacity), "yours": row.get("yours", row.cargo),
				"factions": row.get("factions", {})})
	if ids != _hold_ids:
		_hold_pick.clear()
		for n in names:
			_hold_pick.add_item(n)
		_hold_ids = ids
		_hold_pick.select(maxi(ids.find(was), 0) if not ids.is_empty() else -1)
	_hold_row.visible = not (at_helm and ids.size() == 1)
	var at := _hold_pick.selected
	return picks[at] if at >= 0 and at < picks.size() else {"cargo": {}, "capacity": 0.0, "yours": {}, "factions": {}}


## The hold picked: 0 the ship flown, else a stored ship's ID.
func _craft_id() -> int:
	var at := _hold_pick.selected
	return _hold_ids[at] if at >= 0 and at < _hold_ids.size() else 0


func _for_faction() -> bool:
	return _payer.selected == 1


func _ask(good_id: StringName, selling: bool) -> void:
	var market: Market = _market.get_ref() if _market else null
	if market == null:
		return
	var row: Dictionary = _rows[good_id]
	_answer.text = ""
	_selling = selling
	trade_requested.emit(market, good_id, int(row.amount.value), selling,
			row.sell_total if selling else row.buy_total, _for_faction(), _craft_id())


func _on_answered(why: String) -> void:
	_answer.text = "Refused: %s" % why if why else "Done"
	if why == "":
		traded.emit(_selling)
