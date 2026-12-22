extends HBoxContainer
## The Launch button: a ready room console's HUD (bind_console), or the
## passenger HUD of a carrier with no ready room (HudLayer.show_passenger).
##
## In a ready room it is also the ship picker (hangars slice 3, #46): the
## stored ships we may take, from the server (HangarCapability.choices), each
## with its type and condition. Launch asks for the one picked (the first when
## none is). The list is asked for when shown and every REFRESH_SECONDS while
## it is; the server checks the pick whatever this shows.
##
## At a station it also sells ships (economy slice 7c, #35): ForSale lists the
## offers (HangarCapability.offers); Buy pays from our wallet, Buy for faction
## from our faction's budget; Sell sells back the picked ship of our own (its
## row shows what it fetches). Hidden where nothing is for sale or ours to sell.


signal request_launch

const REFRESH_SECONDS := 2.0

var _hangar: HangarCapability
var _list: ItemList
var _ids: Array[int] = []
var _sales: VBoxContainer
var _for_sale: ItemList
var _offer_ids: Array[String] = []
var _sell_prices := {}  # Stored ship ID -> what it fetches, for our own.


## As a ready room's HUD: Launch asks the server to launch us from its ship,
## in the ship picked when the room has a hangar picker.
func bind_console(console: Console) -> void:
	var ship := console.ship()
	_hangar = console.get_capability(HangarCapability) as HangarCapability
	if _hangar == null:
		if ship:
			request_launch.connect(ship._on_capital_ui_request_launch)  # The passenger HUD's way.
		return
	_add_list()
	_add_sales()
	_hangar.choices_changed.connect(_show_choices)
	_hangar.offers_changed.connect(_show_offers)
	request_launch.connect(_launch_picked)
	_show_choices(_hangar.choices)
	_show_offers(_hangar.offers)
	# Bound before it is shown (HudLayer.show_console): ask once in the tree,
	# then on a timer of its own, which stops with it.
	var timer := Timer.new()
	timer.name = "Refresh"
	timer.wait_time = REFRESH_SECONDS
	timer.autostart = true
	timer.timeout.connect(_ask)
	add_child(timer)
	tree_entered.connect(_ask, CONNECT_DEFERRED)
	if is_inside_tree():
		_ask()


func _add_list() -> void:
	_list = ItemList.new()
	_list.name = "Ships"
	_list.custom_minimum_size = Vector2(420, 140)
	_list.select_mode = ItemList.SELECT_SINGLE
	_list.theme = preload("res://ui/menu_theme.tres")
	add_child(_list)
	move_child(_list, 0)  # Left of Launch.
	_list.item_activated.connect(func(_index: int) -> void: _launch_picked())


func _add_sales() -> void:
	_sales = VBoxContainer.new()
	_sales.name = "Sales"
	_sales.theme = preload("res://ui/menu_theme.tres")
	_for_sale = ItemList.new()
	_for_sale.name = "ForSale"
	_for_sale.custom_minimum_size = Vector2(320, 100)
	_for_sale.select_mode = ItemList.SELECT_SINGLE
	_sales.add_child(_for_sale)
	var buttons := HBoxContainer.new()
	_sales.add_child(buttons)
	for b: Array in [["Buy", "Buy", _buy.bind(false)], ["BuyForFaction", "Buy for faction", _buy.bind(true)],
			["Sell", "Sell", _sell]]:
		var button := Button.new()
		button.name = b[0]
		button.text = b[1]
		button.pressed.connect(b[2])
		buttons.add_child(button)
	add_child(_sales)
	move_child(_sales, 1)  # Between the ships and Launch.
	_for_sale.item_selected.connect(func(_i: int) -> void: _update_sales())
	_list.item_selected.connect(func(_i: int) -> void: _update_sales())


func _ask() -> void:
	if is_instance_valid(_hangar) and is_inside_tree() and is_visible_in_tree():
		_hangar.ask_choices()


func _show_choices(rows: Array) -> void:
	var picked := _selected_id()  # Only a choice made: Sell must never get the first row by default.
	_list.clear()
	_ids.clear()
	_sell_prices.clear()
	for row: Dictionary in rows:
		_list.add_item(_row_text(row))
		_ids.append(int(row.id))
		if row.has("sell_price"):
			_sell_prices[int(row.id)] = int(row.sell_price)
	var again := _ids.find(picked) if picked != 0 else -1
	if again >= 0:
		_list.select(again)
	$Launch.disabled = rows.is_empty()
	_update_sales()


func _show_offers(rows: Array) -> void:
	var picked := _picked_offer()
	_for_sale.clear()
	_offer_ids.clear()
	for row: Dictionary in rows:
		_for_sale.add_item("%s  %d for sale  %d cr" % [String(row.content_id).get_slice(":", 1).capitalize(),
				int(row.available), int(row.price)])
		_offer_ids.append(String(row.content_id))
	var again := _offer_ids.find(picked)
	if again >= 0:
		_for_sale.select(again)
	_update_sales()


func _update_sales() -> void:
	if _sales == null:
		return
	_sales.visible = not _offer_ids.is_empty() or not _sell_prices.is_empty()
	var nothing := _offer_ids.is_empty()
	(_sales.find_child("Buy", true, false) as Button).disabled = nothing
	(_sales.find_child("BuyForFaction", true, false) as Button).disabled = nothing
	(_sales.find_child("Sell", true, false) as Button).disabled = not _sell_prices.has(_selected_id())


## The offer picked: the one selected, else the first; "" when none.
func _picked_offer() -> String:
	var selected := _for_sale.get_selected_items() if _for_sale else PackedInt32Array()
	if not selected.is_empty() and selected[0] < _offer_ids.size():
		return _offer_ids[selected[0]]
	return _offer_ids[0] if not _offer_ids.is_empty() else ""


## The stored ship selected (not the first by default: Sell needs a choice); 0 when none.
func _selected_id() -> int:
	var selected := _list.get_selected_items() if _list else PackedInt32Array()
	return _ids[selected[0]] if not selected.is_empty() and selected[0] < _ids.size() else 0


func _buy(for_faction: bool) -> void:
	var offer := _picked_offer()
	if is_instance_valid(_hangar) and offer:
		_hangar.ask_buy(offer, for_faction)


func _sell() -> void:
	var id := _selected_id()
	if is_instance_valid(_hangar) and _sell_prices.has(id):
		_hangar.ask_sell(id)


## A row as shown: its type, condition and the hangar it launches from
## ("Aurora Starfury  #12  100%  Cobra Bay Hangar"), or a new ship.
static func _row_text(row: Dictionary) -> String:
	var kind := String(row.content_id).get_slice(":", 1).capitalize()
	if int(row.id) == 0:
		return "%s (new)" % kind
	var text := "%s  #%d  %d%%" % [kind, int(row.id), roundi(float(row.condition) * 100.0)]
	var hangar := String(row.get("hangar", ""))
	text += "  " + hangar if hangar else ""
	return text + ("  yours, sell %d cr" % int(row.sell_price) if row.has("sell_price") else "")


## The ID of the ship picked: the one selected, else the first; 0 when none.
func _picked_id() -> int:
	var selected := _list.get_selected_items() if _list else PackedInt32Array()
	if not selected.is_empty() and selected[0] < _ids.size():
		return _ids[selected[0]]
	return _ids[0] if not _ids.is_empty() else 0


func _launch_picked() -> void:
	if is_instance_valid(_hangar):
		_hangar.ask_launch(_picked_id())


func _on_launch_pressed() -> void:
	Log.log(["Emmit signal: request_launch"], Log.MessageType.INFO)
	emit_signal("request_launch")
