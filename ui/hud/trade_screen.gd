class_name TradeScreen
extends PanelContainer
## Client: trading (#96; owner, 2026-12-27: it never opens by itself). Opened by sitting at a
## Trade console (TradeCapability), where it trades for ships kept in the hangars there
## (Purse.holds; Ship picks which), or at the helm of a ship docked at a market with `opener`,
## for that ship's hold. The `trade` key opens and closes it at both (toggle).
##
## On the left the goods: price and how many are aboard. On the right the one selected: stock,
## who paid for what is aboard, an amount, Buy and Sell, and what a sale would bring
## (SaleQuote). "Pay from" is whose trade it is, the player's own or their faction's, and so
## whose cargo is sold (#97, documentation/trading_shares.md).
##
## Everything it shows was sent by the server (Market.offers, Galaxy.purse), and it only asks:
## Market.request_trade is checked there. Totals are worked out here from the same prices, and
## sent along, so a price that moved meanwhile is refused instead of charged.
##
## Mouse, keys and pad all work it: a row that gets the focus is selected, and the target keys
## change the amount by STEP while it is open.

const INTERVAL := 0.2
const STEP := 10
const WIDTH := 1080.0
const FONT_SIZE := 20
const SMALL := 18
const TITLE_SIZE := 26
const ACCENT := Color(0.45, 0.9, 0.55)
const CHOSEN := Color(0.2, 0.5, 0.3, 0.7)
const DIM := Color(1, 1, 1, 0.65)
const ROW_HEIGHT := 40.0
const DETAILS_HEIGHT := 400.0  # So it seldom moves about as the lines there come and go.
const COLUMNS: Array[float] = [210.0, 90.0, 90.0]

## Buy or Sell was pressed.
signal trade_requested(market: Market, good_id: StringName, count: int, selling: bool, quoted: int,
		for_faction: bool, craft_id: int)

## The server did what was asked last.
signal traded(selling: bool)

## At a docked helm while this is shut: opens it. HudLayer adds it beside this.
var opener := Button.new()

var _galaxy: Galaxy
var _open := false  # At a docked helm: the player opened it.
var _selling := false  # What was asked last.
var _since := INTERVAL
var _market: WeakRef
var _good := &""  # The good selected.
var _amount := 1
var _amount_is_for := []  # What _amount was last set for: a new good, ship or payer starts afresh.
var _most_to_buy := 0
var _most_to_sell := 0
var _funds := 0
var _buy_total := 0
var _sell_total := 0
var _rows := {}  # Good ID -> its row: a Button with its price and aboard labels.
var _group := ButtonGroup.new()
var _hold_ids: Array[int] = []  # Per _hold_pick item: 0 the ship flown, else a stored ship's ID.

var _title := _label("", TITLE_SIZE, ACCENT)
var _close := _button("Close")
var _payer := OptionButton.new()
var _hold_row := HBoxContainer.new()
var _hold_pick := OptionButton.new()
var _hold_label := _label("", SMALL, DIM)
var _list := VBoxContainer.new()
var _details := VBoxContainer.new()
var _good_name := _label("", TITLE_SIZE)
var _stock := _label("", SMALL, Color(1, 1, 1, 0.8))
var _aboard := _label("", SMALL)
var _amount_edit := LineEdit.new()
var _minus := _button("−", 48.0)
var _buy := _button("Buy", 260.0)
var _sell := _button("Sell", 260.0)
var _why := _label("", SMALL, DIM)
var _sale := GridContainer.new()
var _answer := _label("", FONT_SIZE, ACCENT)
var _help := _label("", SMALL, DIM)
var _keys := _label("", SMALL, ACCENT)


func _init() -> void:
	name = "TradeScreen"
	visible = false
	custom_minimum_size.x = WIDTH
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.06, 0.07, 0.08, 0.93)
	back.border_color = Color(1, 1, 1, 0.25)
	back.set_border_width_all(1)
	back.set_content_margin_all(20.0)
	add_theme_stylebox_override("panel", back)
	var box := _column(12)
	add_child(box)
	var top := HBoxContainer.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	_close.pressed.connect(toggle)
	top.add_child(_close)
	box.add_child(top)
	box.add_child(_picker([_label("Pay from"), _payer]))
	_hold_row.add_theme_constant_override("separation", 12)
	_hold_row.add_child(_label("Ship"))
	_hold_row.add_child(_hold_pick)
	box.add_child(_picker([_hold_row, _hold_label]))
	box.add_child(HSeparator.new())
	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 28)
	_list.add_theme_constant_override("separation", 2)
	middle.add_child(_list)
	middle.add_child(VSeparator.new())
	_fill_details()
	middle.add_child(_details)
	box.add_child(middle)
	box.add_child(HSeparator.new())
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_help)
	box.add_child(_keys)
	opener.name = "TradeOpener"
	opener.visible = false
	opener.focus_mode = Control.FOCUS_NONE  # Space and Enter stay with flying.
	opener.add_theme_font_size_override("font_size", FONT_SIZE)
	opener.custom_minimum_size = Vector2(380, 56)
	opener.pressed.connect(toggle)


func _picker(parts: Array[Control]) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for part in parts:
		row.add_child(part)
	for pick: OptionButton in [_payer, _hold_pick]:
		pick.add_theme_font_size_override("font_size", FONT_SIZE)
		pick.custom_minimum_size.y = 40.0
	return row


func _fill_details() -> void:
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 10)
	_details.custom_minimum_size.y = DETAILS_HEIGHT
	for label: Label in [_stock, _aboard, _why, _answer]:  # A long line never widens the panel.
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for label: Label in [_good_name, _stock, _aboard]:
		_details.add_child(label)
	var amount := HBoxContainer.new()
	amount.add_theme_constant_override("separation", 8)
	amount.add_child(_label("Amount"))
	_minus.pressed.connect(change_amount.bind(-1))
	amount.add_child(_minus)
	_amount_edit.focus_mode = Control.FOCUS_CLICK  # A pad can't type: it passes by.
	_amount_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_amount_edit.custom_minimum_size = Vector2(90, 44)
	_amount_edit.add_theme_font_size_override("font_size", FONT_SIZE)
	_amount_edit.text_changed.connect(_on_amount_typed)
	_amount_edit.focus_exited.connect(func() -> void: _amount_edit.text = str(_amount))
	amount.add_child(_amount_edit)
	amount.add_child(_button("+", 48.0, change_amount.bind(1)))
	amount.add_child(_button("Max buy", 100.0, func() -> void: set_amount(_most_affordable())))
	amount.add_child(_button("Max sell", 100.0, func() -> void: set_amount(_most_to_sell)))
	_details.add_child(amount)
	var trade := HBoxContainer.new()
	trade.add_theme_constant_override("separation", 12)
	_buy.pressed.connect(_ask.bind(false))
	_sell.pressed.connect(_ask.bind(true))
	trade.add_child(_buy)
	trade.add_child(_sell)
	for button: Button in [_buy, _sell]:
		button.focus_neighbor_bottom = ^"."  # Nothing below: not the nearest row of the list.
	_details.add_child(trade)
	_details.add_child(_why)
	_sale.columns = 2
	_sale.add_theme_constant_override("h_separation", 24)
	_details.add_child(_sale)
	_details.add_child(_answer)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	if opener.is_inside_tree():
		opener.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		opener.grow_horizontal = Control.GROW_DIRECTION_BOTH
		opener.grow_vertical = Control.GROW_DIRECTION_BEGIN
		opener.offset_bottom = -164.0  # Above the Launch button of a ship's passenger HUD.
	_galaxy = Galaxy.find_for(self)
	trade_requested.connect(func(market: Market, good_id: StringName, count: int, selling: bool,
			quoted: int, for_faction: bool, craft_id: int) -> void:
			market.request_trade.rpc_id(1, good_id, count, selling, quoted, for_faction, craft_id))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since >= INTERVAL:
		_since = 0.0
		update()


## Looks at where the player is now: shown at a Trade console, or at a docked helm once opened.
func update() -> void:
	var me := _me()
	var docked_at := _market_at_helm(me)
	if docked_at == null:
		_open = false
	if at_console(me):
		refresh(Market.aboard(me), _galaxy.purse, me, false)
	else:
		refresh(docked_at if _open else null, _galaxy.purse, me)
	opener.visible = docked_at != null and not visible
	if opener.visible:
		opener.text = "  ".join([opener_text(docked_at)] + _pressed_for([&"trade"]))
	if visible:
		_keys.text = _keys_text()
		_close.text = "  ".join(["Close"] + _pressed_for([&"trade"]))


## Whether [param me] sits at a Trade console.
static func at_console(me: Character) -> bool:
	return me != null and me.current_console != null and me.current_console.get_capability(TradeCapability) != null


## The market [param me] can trade with from the helm they are at; null for none, or one that
## trades nothing (an arena's).
static func _market_at_helm(me: Character) -> Market:
	var market := Market.open_to(me) if me else null
	return market if market and not market.goods().is_empty() else null


static func opener_text(market: Market) -> String:
	return "Trade with %s" % market.object.name


## Opens or closes it, as the `trade` key, `opener` and Close do. Aboard a station or carrier
## that means taking its Trade console, and going back to the ready room to launch.
func toggle() -> void:
	var me := _me()
	if me == null or me.current_ship == null:
		return
	var ship := me.current_ship
	if at_console(me):
		var ready_room := ship.ready_room()
		if ready_room:
			ship.crew.request_console.rpc_id(1, ship.get_path_to(ready_room))
		else:
			ship.crew.request_leave_console.rpc_id(1)
	elif _market_at_helm(me):
		_open = not _open
		update()
	elif may_go_to_console(me):
		ship.crew.request_console.rpc_id(1, ship.get_path_to(console_of(ship)))


## The Trade console aboard [param ship], or null.
static func console_of(ship: Ship) -> Console:
	for console in CrewConsoles.consoles_of(ship):
		if console.get_capability(TradeCapability):
			return console
	return null


## Whether the `trade` key takes [param me] to the Trade console aboard: from no console or one
## for anybody (the ready room), never from a helm, a turret or the deck. Nor where nothing is
## traded (an arena's stations).
static func may_go_to_console(me: Character) -> bool:
	if me == null or me.current_ship == null or console_of(me.current_ship) == null:
		return false
	var market := Market.aboard(me)
	if market == null or market.goods().is_empty():
		return false
	return me.current_console == null \
			or me.current_console.capabilities.all(func(c: ConsoleCapability) -> bool: return c.is_public())


func _input(event: InputEvent) -> void:
	if _galaxy == null or not _hears_keys():
		return
	if event.is_action_pressed(&"trade"):
		if visible or _market_at_helm(_me()) or may_go_to_console(_me()):
			toggle()
			get_viewport().set_input_as_handled()
	elif not visible:
		return
	elif _galaxy.hud.radial.visible and (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		_galaxy.hud.radial.take(event)  # LB and RB are the wheel's while it is open.
		get_viewport().set_input_as_handled()  # The stick points there; the wheel reads it itself.
	elif event.is_action_pressed(&"target_next"):
		change_amount(STEP)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"target_prev"):
		change_amount(-STEP)
		get_viewport().set_input_as_handled()


## Not while the main menu is up, or something else is being typed in.
func _hears_keys() -> bool:
	var menu := get_tree().get_first_node_in_group(RadialMenu.MENU_GROUP) as Control
	if menu and menu.is_visible_in_tree():
		return false
	var focused := get_viewport().gui_get_focus_owner()
	return not (focused is LineEdit or focused is TextEdit) or is_ancestor_of(focused)


## Shows [param market] to [param me], who has [param purse]; null hides it.
## [param at_helm]: they fly a ship docked there, whose hold is offered first;
## else only the stored ships' holds the server sent (Purse.holds).
func refresh(market: Market, purse: Purse, me: Character, at_helm := true) -> void:
	var opening := market != null and not visible
	visible = market != null
	var before: Market = _market.get_ref() if _market else null
	if market != before:
		if before and before.trade_answered.is_connected(_on_answered):
			before.trade_answered.disconnect(_on_answered)
		_market = weakref(market) if market else null
		_answer.text = ""
		if market:
			market.trade_answered.connect(_on_answered)
	if market == null:
		_amount_is_for = []  # Opened again, the amount starts afresh.
		return
	if _rows.keys() != market.goods():
		_build(market)
	_title.text = opener_text(market)
	var chosen := _show_holds(purse, at_helm)
	_show_payers(purse, me, not (chosen.factions as Dictionary).is_empty())
	_help.text = help_text(purse) if me and me.faction else ""
	_help.visible = _help.text != "" and not _rows.is_empty()
	var used := 0.0
	for id: StringName in chosen.cargo:
		used += chosen.cargo[id] * Content.registry.good(id).volume_m3
	var capacity: float = chosen.capacity
	_hold_label.text = "Nothing is traded here." if _rows.is_empty() \
			else "No ship here that you can load" if _hold_ids.is_empty() \
			else "This ship has no cargo hold" if capacity == 0.0 \
			else "Hold: %.1f m³ (unlimited)" % used if capacity < 0.0 \
			else "Hold: %.1f of %.1f m³" % [used, capacity]
	for id: StringName in _rows:
		var aboard: int = chosen.cargo.get(id, 0)
		_rows[id].price.text = _number(market.price(id))
		_rows[id].aboard.text = _number(aboard) if aboard > 0 else ""
	if not _rows.has(_good):
		_select(_first_good(chosen.cargo))
	_details.visible = _rows.has(_good)
	if _details.visible:
		_show_good(market, purse, me, chosen, INF if capacity < 0.0 else capacity - used)
	if opening and _rows.has(_good):
		(_rows[_good].button as Button).grab_focus.call_deferred()


## A good that is aboard, to sell, else the first.
func _first_good(cargo: Dictionary) -> StringName:
	for id: StringName in _rows:
		if cargo.get(id, 0) > 0:
			return id
	return _rows.keys()[0] if not _rows.is_empty() else &""


## The right side: the good selected, in the hold [param chosen] with [param free] m³ left.
func _show_good(market: Market, purse: Purse, me: Character, chosen: Dictionary, free: float) -> void:
	var good := Content.registry.good(_good)
	var theirs := _for_faction()
	var side := me.faction.resource_name if me and me.faction else "Your faction"
	var sellable: int = (chosen.factions if theirs else chosen.yours).get(_good, 0)
	var fits := 0x7fffffff if is_inf(free) else maxi(floori((free + 1e-6) / good.volume_m3), 0)
	_most_to_buy = mini(market.sells_up_to(_good), fits)
	_most_to_sell = mini(market.buys_up_to(_good), sellable)
	_funds = purse.cargo_budget if theirs else purse.money
	var amount_is_for := [market.get_instance_id(), _good, _craft_id(), theirs]
	if amount_is_for != _amount_is_for:
		_amount_is_for = amount_is_for
		_amount = maxi(_most_to_sell, 1)
		_amount_edit.text = str(_amount)
	# Totals only within what can be traded: a quote counts unit by unit.
	_buy_total = market.quote_buy(_good, _amount) if _amount <= _most_to_buy else 0
	_sell_total = market.quote_sell(_good, _amount) if _amount <= _most_to_sell else 0
	_good_name.text = good.display_name
	_stock.text = "%s in stock. %s still buys %s." % [_number(market.stock(_good)), market.object.name,
			_number(market.buys_up_to(_good))]
	_aboard.text = aboard_text(_good, chosen, side)
	var no_buy := _why_not_buy(market, fits, side)
	var no_sell := _why_not_sell(market, chosen, sellable, side)
	_buy.disabled = no_buy != ""
	_sell.disabled = no_sell != ""
	_buy.text = "Buy" if no_buy else "Buy %s for %s" % [_number(_amount), _number(_buy_total)]
	_sell.text = "Sell" if no_sell else "Sell %s for %s" % [_number(_amount), _number(_sell_total)]
	var why := PackedStringArray()
	if no_buy:
		why.append("Can't buy: %s." % no_buy)
	if no_sell and chosen.cargo.get(_good, 0) > 0:
		why.append("Can't sell: %s." % no_sell)
	_why.text = "\n".join(why)
	_why.visible = not why.is_empty()
	_show_sale({} if no_sell else _sale_quote(market, purse, me, chosen), side, purse)


func _why_not_buy(market: Market, fits: int, side: String) -> String:
	if _hold_ids.is_empty():
		return "no ship here that you can load"
	if _amount > market.sells_up_to(_good):
		if market.stock(_good) > market.sells_up_to(_good):
			return "%s is short of it and sells none" % market.object.name
		return "only %s in stock" % _number(market.stock(_good)) if market.stock(_good) > 0 else "none in stock"
	if _amount > fits:
		return "room for only %s" % _number(fits)
	if _for_faction() and _funds < 0:
		return "you may not spend %s's money" % side
	if _buy_total > _funds:
		return "it costs %s, and you may spend %s of %s's money" % [_number(_buy_total), _number(_funds), side] \
				if _for_faction() else "it costs %s, and you have %s" % [_number(_buy_total), _number(_funds)]
	return ""


func _why_not_sell(market: Market, chosen: Dictionary, sellable: int, side: String) -> String:
	if _amount > sellable:
		if sellable > 0:
			return "only %s of it %s to sell this way" % [_number(sellable), "is yours" if not _for_faction() else "is %s's" % side]
		var other: Dictionary = chosen.yours if _for_faction() else chosen.factions
		if other.get(_good, 0) > 0:
			return "that is yours. Pay from: You" if _for_faction() else "that is %s's. Pay from: %s" % [side, side]
		return "it is somebody else's" if chosen.cargo.get(_good, 0) > 0 else "none aboard"
	if _amount > market.buys_up_to(_good):
		return "%s buys only %s more" % [market.object.name, _number(market.buys_up_to(_good))]
	return ""


func _sale_quote(market: Market, purse: Purse, me: Character, chosen: Dictionary) -> Dictionary:
	var lots: Dictionary = chosen.lots.get("factions" if _for_faction() else "yours", {})
	return SaleQuote.of(market, _good, _amount, lots.get(_good, []), _for_faction(), purse.share if me and me.faction else 0,
			purse.cut, func(count: int) -> int:
				return _galaxy.state.objectives.reward_for(market.object.ship_id, _good, count, me.faction,
						_galaxy.factions, me.cover_faction()) if _galaxy and me else 0)


## What a sale would bring, a line each; nothing for {} (none aboard, or its cost isn't known).
func _show_sale(quote: Dictionary, side: String, purse: Purse) -> void:
	var lines := sale_lines(quote, _amount, _for_faction(), side, purse.share, purse.cut)
	while _sale.get_child_count() < lines.size() * 2:
		var at_right := _sale.get_child_count() % 2 == 1
		var label := _label("", SMALL)
		if at_right:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_sale.add_child(label)
	for i in _sale.get_child_count():
		var label := _sale.get_child(i) as Label
		@warning_ignore("integer_division")
		var row := i / 2
		label.visible = row < lines.size()
		if label.visible:
			label.text = lines[row][i % 2]
			label.modulate = ACCENT if row == lines.size() - 1 else Color(1, 1, 1, 0.85)


## [[what, credits], ...] for [param quote] (SaleQuote.of), the last what the player gets.
static func sale_lines(quote: Dictionary, count: int, for_faction: bool, side: String, share: int,
		cut: int) -> Array:
	if quote.is_empty():
		return []
	var out := [["If you sell %s" % _number(count), _number(quote.sale)]]
	if quote.reward > 0:
		out.append(["Contract reward", _number(quote.reward)])
	out.append(["%s paid" % (side if for_faction else "You"), "−" + _number(quote.paid)])
	out.append(["Profit" if quote.profit >= 0 else "Loss", _number(absi(quote.profit))])
	if for_faction:
		out.append(["You get %d%% of the profit" % cut, BalanceLabel.credits(quote.get)])
		return out
	if quote.taken > 0:
		out.append(["%s takes %d%% of the profit" % [side, share], "−" + _number(quote.taken)])
	out.append(["You get", BalanceLabel.credits(quote.get)])
	return out


## Who paid for the [param good_id] in the hold [param chosen], and how much.
static func aboard_text(good_id: StringName, chosen: Dictionary, side: String) -> String:
	var lines := PackedStringArray()
	var left: int = chosen.cargo.get(good_id, 0)
	if left == 0:
		return "None aboard."
	if (chosen.lots as Dictionary).is_empty():
		return "Aboard: %s." % _number(left)  # An older server doesn't say whose, or what it cost.
	for whose: String in ["yours", "factions"]:
		var count: int = chosen[whose].get(good_id, 0)
		if count == 0:
			continue
		left -= count
		var line := "Aboard: %s, %s." % [_number(count), "yours" if whose == "yours" else side + "'s"]
		var rows: Array = chosen.lots.get(whose, {}).get(good_id, [])
		if not rows.is_empty():
			var paid: int = rows.reduce(func(sum: int, row: Array) -> int: return sum + int(row[1]), 0)
			line += " %s paid %s (%s each)." % ["You" if whose == "yours" else "It", BalanceLabel.credits(paid),
					_number(roundi(float(paid) / count))] if paid > 0 else " It cost nothing."
		lines.append(line)
	if left > 0:
		lines.append("Aboard: %s, somebody else's." % _number(left))
	return "\n".join(lines)


func _build(market: Market) -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows = {}
	_list.add_child(_row_of(["Good", "Price", "Aboard"], SMALL, DIM))
	for id in market.goods():
		var cells := _row_of([Content.registry.good(id).display_name, "", ""], FONT_SIZE, Color.WHITE)
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _group
		button.custom_minimum_size.y = ROW_HEIGHT
		var colors := {"normal": Color.TRANSPARENT, "hover": Color(1, 1, 1, 0.08), "pressed": CHOSEN, "hover_pressed": CHOSEN}
		for state: String in colors:
			var back := StyleBoxFlat.new()
			back.bg_color = colors[state]
			button.add_theme_stylebox_override(state, back)
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(cells)
		cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button.pressed.connect(_pick_good.bind(id))
		button.focus_entered.connect(_pick_good.bind(id))
		_list.add_child(button)
		var labels := cells.get_child(0)
		_rows[id] = {"button": button, "price": labels.get_child(1), "aboard": labels.get_child(2)}
	if _rows.has(_good):
		_select(_good)


static func _row_of(texts: Array, font_size: int, color: Color) -> MarginContainer:
	var margin := MarginContainer.new()
	for side: String in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 10)
	for side: String in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 6)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	for i in texts.size():
		var label := _label(texts[i], font_size, color)
		label.custom_minimum_size.x = COLUMNS[i]
		if i > 0:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(label)
	return margin


## The player picked [param id]: its details show at once.
func _pick_good(id: StringName) -> void:
	_select(id)
	_answer.text = ""
	_since = INTERVAL


func _select(id: StringName) -> void:
	_good = id
	for other: StringName in _rows:  # Their group only sees to it for a click.
		(_rows[other].button as Button).set_pressed_no_signal(other == id)
	if _rows.has(id):  # Left leads back to this row: another would be selected by it.
		for button: Button in [_minus, _buy]:
			button.focus_neighbor_left = button.get_path_to(_rows[id].button)


func change_amount(by: int) -> void:
	# From 1, the first step of ten is to ten.
	set_amount(by if _amount == 1 and by > 1 else _amount + by)


## Up to what can be bought or sold now.
func set_amount(to: int) -> void:
	_amount = clampi(to, 1, maxi(maxi(_most_to_buy, _most_to_sell), 1))
	_amount_edit.text = str(_amount)
	_since = INTERVAL


func _on_amount_typed(text: String) -> void:
	_amount = clampi(text.to_int(), 1, maxi(maxi(_most_to_buy, _most_to_sell), 1))
	_since = INTERVAL  # The text itself is left alone until they are done.


## As many as there are, fit and can be paid for.
func _most_affordable() -> int:
	var market: Market = _market.get_ref() if _market else null
	if market == null:
		return 1
	var least := 0
	var most := maxi(_most_to_buy, 0)
	while least < most:  # Each more costs more, so halve the range.
		@warning_ignore("integer_division")
		var middle := (least + most + 1) / 2
		if market.quote_buy(_good, middle) <= _funds:
			least = middle
		else:
			most = middle - 1
	return least


## The rule of trading for oneself and for the faction, with this faction's numbers (owner's
## words, 2026-12-27).
static func help_text(purse: Purse) -> String:
	if purse.share == 0 and purse.cut == 0:
		return ""  # Nothing is shared.
	return ("Whoever pays for cargo gets the money when it's sold. "
			+ "Trade with your own money and your faction takes %d%% of the profit. " % purse.share
			+ "Trade with your faction's money and you get %d%% of the profit." % purse.cut)


## What the keys or buttons do here, by the player's own bindings on the device in hand.
func _keys_text() -> String:
	var out := PackedStringArray()
	for hint: Array in [[[&"ui_up", &"ui_down", &"ui_left", &"ui_right"], "move"], [[&"ui_accept"], "press"],
			[[&"target_prev"], "%d fewer" % STEP], [[&"target_next"], "%d more" % STEP], [[&"trade"], "close"]]:
		var pressed := _pressed_for(hint[0])
		if hint[1] == "move" and _galaxy.hud.help.device == InputHints.KEYBOARD:
			pressed = ["Arrows"]
		if not pressed.is_empty():
			out.append("%s: %s" % [" ".join(pressed), hint[1]])
	return "      ".join(out)


func _pressed_for(actions: Array) -> Array:
	var help := _galaxy.hud.help
	return Array(InputHints.texts(actions, help.device, help.layout_of(help.device)))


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


## Fills Ship with the holds [param purse] offers (the ship flown first when
## [param at_helm]), keeping the one picked by its ID; hidden while the ship
## flown is the only one. Returns the picked one's {cargo, capacity, yours, factions, lots}.
func _show_holds(purse: Purse, at_helm: bool) -> Dictionary:
	var was := _craft_id()
	var names: Array[String] = []
	var ids: Array[int] = []
	var picks: Array[Dictionary] = []
	if at_helm:
		names.append("This ship")
		ids.append(0)
		picks.append({"cargo": purse.cargo, "capacity": purse.capacity, "yours": purse.yours,
				"factions": purse.factions, "lots": purse.lots})
	for row: Dictionary in purse.holds:
		var kind := String(row.content_id).get_slice(":", 1).capitalize()
		names.append("%s  #%d  (%s)" % [kind, int(row.id), row.hangar])
		ids.append(int(row.id))
		picks.append({"cargo": row.cargo, "capacity": float(row.capacity), "yours": row.get("yours", row.cargo),
				"factions": row.get("factions", {}), "lots": row.get("lots", {})})
	if ids != _hold_ids:
		_hold_pick.clear()
		for n in names:
			_hold_pick.add_item(n)
		_hold_ids = ids
		_hold_pick.select(maxi(ids.find(was), 0) if not ids.is_empty() else -1)
	_hold_row.visible = not ids.is_empty() and not (at_helm and ids.size() == 1)
	var at := _hold_pick.selected
	return picks[at] if at >= 0 and at < picks.size() \
			else {"cargo": {}, "capacity": 0.0, "yours": {}, "factions": {}, "lots": {}}


## The hold picked: 0 the ship flown, else a stored ship's ID.
func _craft_id() -> int:
	var at := _hold_pick.selected
	return _hold_ids[at] if at >= 0 and at < _hold_ids.size() else 0


func _for_faction() -> bool:
	return _payer.selected == 1


func _ask(selling: bool) -> void:
	var market: Market = _market.get_ref() if _market else null
	if market == null:
		return
	_answer.text = ""
	_selling = selling
	trade_requested.emit(market, _good, _amount, selling, _sell_total if selling else _buy_total,
			_for_faction(), _craft_id())


func _on_answered(why: String) -> void:
	_answer.text = "Refused: %s" % why if why else "Sold" if _selling else "Bought"
	if why == "":
		traded.emit(_selling)


func _me() -> Character:
	return _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null


## 1234 as "1,234".
static func _number(n: int) -> String:
	return BalanceLabel.credits(n).trim_suffix(" cr")


static func _label(text: String, font_size := FONT_SIZE, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.modulate = color
	return label


static func _button(text: String, width := 0.0, on_press := Callable()) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, 44)
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	if on_press.is_valid():
		button.pressed.connect(on_press)
	return button


static func _column(separation: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	return box
