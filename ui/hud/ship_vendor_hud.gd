extends HBoxContainer
## The ship vendor console's HUD (bind_console; ShipVendorCapability): on the
## left what is for sale, bought from our wallet or our faction's budget; on the
## right our own ships kept here and what each fetches. Launching is the ready
## room's.
##
## The lists are asked for when shown and every REFRESH_SECONDS while they are.
## Nothing is picked for the player, so no press buys or sells by accident.

const REFRESH_SECONDS := 2.0

var _vendor: ShipVendorCapability
var _offer_ids: Array[String] = []
var _own_ids: Array[int] = []

@onready var _for_sale: ItemList = %ForSale
@onready var _own: ItemList = %OwnShips


func bind_console(console: Console) -> void:
	_vendor = console.get_capability(ShipVendorCapability) as ShipVendorCapability


func _ready() -> void:
	_for_sale.item_selected.connect(func(_i: int) -> void: _update_buttons())
	_own.item_selected.connect(func(_i: int) -> void: _update_buttons())
	%Buy.pressed.connect(_buy.bind(false))
	%BuyForFaction.pressed.connect(_buy.bind(true))
	%Sell.pressed.connect(_sell)
	$Refresh.wait_time = REFRESH_SECONDS
	$Refresh.timeout.connect(_ask)
	if _vendor:
		_vendor.lists_changed.connect(_show_lists)
		_show_lists()
		_ask.call_deferred()


func _ask() -> void:
	if is_instance_valid(_vendor) and is_visible_in_tree():
		_vendor.ask_lists()


## Shows both lists, keeping what was picked if it is still there.
func _show_lists() -> void:
	var offer := _picked_offer()
	var own := _picked_own()
	_for_sale.clear()
	_offer_ids.clear()
	for row: Dictionary in _vendor.offers:
		_for_sale.add_item("%s  %d for sale  %d cr" % [String(row.content_id).get_slice(":", 1).capitalize(),
				int(row.available), int(row.price)])
		_offer_ids.append(String(row.content_id))
	_own.clear()
	_own_ids.clear()
	for row: Dictionary in _vendor.own_ships:
		_own.add_item("%s  sells for %d cr" % [HangarCapability.row_text(row), int(row.sell_price)])
		_own_ids.append(int(row.id))
	if offer in _offer_ids:
		_for_sale.select(_offer_ids.find(offer))
	if own in _own_ids:
		_own.select(_own_ids.find(own))
	%ForSaleTitle.text = "Ships for sale" if not _offer_ids.is_empty() else "No ships for sale"
	%OwnTitle.text = "Your ships here (launch from the ready room)" if not _own_ids.is_empty() \
			else "None of your ships are here"
	_update_buttons()


func _update_buttons() -> void:
	%Buy.disabled = _picked_offer() == ""
	%BuyForFaction.disabled = _picked_offer() == ""
	%Sell.disabled = _picked_own() == 0


## The content ID picked, "" when none is.
func _picked_offer() -> String:
	var selected := _for_sale.get_selected_items()
	return _offer_ids[selected[0]] if not selected.is_empty() else ""


## The ID of our ship picked, 0 when none is.
func _picked_own() -> int:
	var selected := _own.get_selected_items()
	return _own_ids[selected[0]] if not selected.is_empty() else 0


func _buy(for_faction: bool) -> void:
	var offer := _picked_offer()
	if is_instance_valid(_vendor) and offer:
		_vendor.ask_buy(offer, for_faction)


func _sell() -> void:
	var id := _picked_own()
	if is_instance_valid(_vendor) and id != 0:
		_vendor.ask_sell(id)
