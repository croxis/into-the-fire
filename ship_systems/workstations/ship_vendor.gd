class_name ShipVendorCapability
extends ConsoleCapability
## A ship vendor's console: buying the small ships a station (or the Raider
## carrier) sells and selling it your own (economy slice 7c, #35). A console of
## its own since 2026-12-26 (owner: buying was confusing beside Launch in the
## ready room). A ship bought here waits in the hangar; the ready room launches it.
##
## Who asks comes from the connection and must sit here (seated); ShipSales
## checks the rest. The server answers that peer alone (_receive_lists), tells
## the outcome by comms and sends the lists again.

## Client: the server sent what is for sale (offers) and our ships here (own_ships).
signal lists_changed()

## Client: the last offers the server sent: {content_id, available, price}.
var offers: Array = []
## Client: our own ships kept here, as last sent (ShipSales.own_ships).
var own_ships: Array = []


func is_public() -> bool:
	return true


## Client: asks the server for both lists.
func ask_lists() -> void:
	request_lists.rpc_id(1)


## Client: asks the server to buy a [param content_id], from our faction's
## budget if [param for_faction], else our wallet.
func ask_buy(content_id: String, for_faction: bool) -> void:
	request_buy_ship.rpc_id(1, content_id, for_faction)


## Client: asks the server to buy back our ship [param craft_id].
func ask_sell(craft_id: int) -> void:
	request_sell_ship.rpc_id(1, craft_id)


## A client asks for the lists: answered only when its player sits here.
@rpc("any_peer", "call_local", "reliable")
func request_lists() -> void:
	if not multiplayer.is_server():
		return
	_send_lists(_sender())


## A client asks to buy a [param content_id] here (ShipSales.buy), from its
## faction's budget if [param for_faction].
@rpc("any_peer", "call_local", "reliable")
func request_buy_ship(content_id: String, for_faction: bool) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var who := seated(peer)
	if who == null:
		return
	var station := (get_parent() as Console).ship()
	var why := ShipSales.buy(station, who, StringName(content_id), for_faction)
	ShipLaunch.tell(station, who, "Purchase refused: " + why if why \
			else "Bought a %s for %d cr" % [content_id.get_slice(":", 1).capitalize(),
					HangarUpkeep.replacement_price(StringName(content_id))])
	_send_lists(peer)


## A client asks to sell its ship [param craft_id] back here (ShipSales.sell).
@rpc("any_peer", "call_local", "reliable")
func request_sell_ship(craft_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var who := seated(peer)
	if who == null:
		return
	var station := (get_parent() as Console).ship()
	var price := ShipSales.price_of(station, craft_id)
	var why := ShipSales.sell(station, who, craft_id)
	ShipLaunch.tell(station, who, "Sale refused: " + why if why else "Sold #%d for %d cr" % [craft_id, price])
	_send_lists(peer)


## Server: what is for sale and their own ships, to the player on [param peer]
## alone, when they sit here.
func _send_lists(peer: int) -> void:
	var who := seated(peer)
	if who == null:
		return
	var station := (get_parent() as Console).ship()
	var on_sale: Array = []
	for offer in ShipSales.offers(station):
		on_sale.append({"content_id": String(offer.content_id), "available": offer.available, "price": offer.price})
	var theirs: Array = ShipSales.own_ships(station, who)
	if peer == multiplayer.get_unique_id():
		_receive_lists(on_sale, theirs)  # The host's own player.
	elif peer in multiplayer.get_peers():
		_receive_lists.rpc_id(peer, on_sale, theirs)


@rpc("authority", "call_remote", "reliable")
func _receive_lists(on_sale: Array, theirs: Array) -> void:
	offers = on_sale
	own_ships = theirs
	lists_changed.emit()
