class_name HangarCapability
extends ConsoleCapability
## A console you launch from: a carrier's ready room (consoles slice 1, owner
## 2026-11-29: the Launch button becomes a console holding any number of
## characters). Pilots sitting at it launch with ShipLaunch, as passengers did:
## leaving the carrier vacates their seat.
##
## Ship picker (hangars slice 3, #46): a player seated here asks for the stored
## ships they may take (request_ships; the server answers that peer alone,
## _receive_ships), picks one and asks to launch in it (request_launch_ship).
## Who asks comes from the connection; the craft ID is only a choice, which
## ShipLaunch checks against what the carrier holds and AccessRules, when asked
## and again when a queued launch goes. Deck control still decides bays, queues
## and approval.
##
## Ship sales (economy slice 7c, #35): at a station the same answer also brings
## what it sells (_receive_offers; ShipSales.offers) and, on the player's own
## ships, what each fetches sold back (sell_price). request_buy_ship and
## request_sell_ship ask ShipSales, the buyer from the connection as for a
## launch; the answer is told by comms and both lists are sent again.

## Client: the server sent the stored ships we may take (choices).
signal choices_changed(rows: Array)
## Client: the server sent what this station sells (offers).
signal offers_changed(rows: Array)

## Client: the last list the server sent: {id, content_id, condition, hangar}, oldest
## first; id 0 is a new ship (a carrier without a kept one, ShipLaunch.choices_for).
## A row of our own that the station buys back has its sell_price.
var choices: Array = []
## Client: the last offers the server sent: {content_id, available, price}.
var offers: Array = []


## Server: launches [param character], sitting at this console, from its
## carrier (ShipLaunch.launch), in the stored ship [param craft_id] (0: the
## first it may take). Returns why not, "" when launched.
func launch(character: Character, ids: WorldIds, craft_id := 0) -> String:
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	if carrier == null or character.current_console != console:
		return "not in this hangar"
	return ShipLaunch.launch(carrier, character, ids, craft_id)


## Client: asks the server for the stored ships we may take.
func ask_choices() -> void:
	request_ships.rpc_id(1)


## Client: asks the server to launch us in stored ship [param craft_id] (0: the
## first we may take).
func ask_launch(craft_id: int) -> void:
	Log.log(["Asking to launch ship ", craft_id, " from ", _carrier_name()], Log.MessageType.INFO)
	request_launch_ship.rpc_id(1, craft_id)


## Client: asks the server to buy a [param content_id], from our faction's
## budget if [param for_faction], else our wallet.
func ask_buy(content_id: String, for_faction: bool) -> void:
	request_buy_ship.rpc_id(1, content_id, for_faction)


## Client: asks the server to buy back our ship [param craft_id].
func ask_sell(craft_id: int) -> void:
	request_sell_ship.rpc_id(1, craft_id)


## A client asks for the stored ships it may take. Answered to that peer only,
## and only when its player sits here (ships_for_peer).
@rpc("any_peer", "call_local", "reliable")
func request_ships() -> void:
	if not multiplayer.is_server():
		return
	_send_lists(_sender())


## Server: the stored ships and the offers, to the player on [param peer]
## alone, when they sit here.
func _send_lists(peer: int) -> void:
	var rows: Variant = ships_for_peer(peer)
	if rows == null:
		return
	var console := get_parent() as Console
	var on_sale: Array = []
	for offer in ShipSales.offers(console.ship()):
		on_sale.append({"content_id": String(offer.content_id), "available": offer.available, "price": offer.price})
	if peer == multiplayer.get_unique_id():
		_receive_ships(rows)  # The host's own player.
		_receive_offers(on_sale)
	elif peer in multiplayer.get_peers():
		_receive_ships.rpc_id(peer, rows)
		_receive_offers.rpc_id(peer, on_sale)


## Server: the player on [param peer] when they sit at this console, else null.
func seated(peer: int) -> Character:
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	var galaxy := carrier.galaxy if carrier else null
	if galaxy == null:
		return null
	var player: Player = galaxy.get_node("Players").find_player_by_netid(peer)
	var who := galaxy.zones.player_character(player.player_id) if player else null
	if who == null or who.current_ship != carrier or who.current_console != console:
		return null
	return who


## Server: the rows for the player on [param peer] (ShipLaunch.choices_for),
## or null when no player of that peer sits at this console: a list goes only
## to a player aboard, in the ready room.
func ships_for_peer(peer: int) -> Variant:
	var who := seated(peer)
	if who == null:
		return null
	var carrier := (get_parent() as Console).ship()
	var rows := ShipLaunch.choices_for(carrier, who, carrier.galaxy.ids)
	ShipSales.add_sell_prices(carrier, who, rows)
	Log.log(["Hangar choices for ", who.name, " on ", carrier.name, ": ", rows.size()], Log.MessageType.INFO)
	return rows


@rpc("authority", "call_remote", "reliable")
func _receive_ships(rows: Array) -> void:
	choices = rows
	Log.log(["Hangar choices from ", _carrier_name(), ": ", rows.size()], Log.MessageType.INFO)
	choices_changed.emit(rows)


@rpc("authority", "call_remote", "reliable")
func _receive_offers(rows: Array) -> void:
	offers = rows
	offers_changed.emit(rows)


## A client asks to buy a [param content_id] here (ShipSales.buy), from its
## faction's budget if [param for_faction]: only a player seated here, from the
## connection; ShipSales checks the rest.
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


## A client asks to sell its ship [param craft_id] back here (ShipSales.sell):
## only a player seated here, from the connection; ShipSales checks it is theirs.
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


## A client asks to launch in stored ship [param craft_id] (0: the first it may
## take): ShipLaunch.request, with the sender from the connection.
@rpc("any_peer", "call_local", "reliable")
func request_launch_ship(craft_id: int) -> void:
	if not multiplayer.is_server():
		return
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	if carrier == null or carrier.galaxy == null:
		return
	ShipLaunch.request(carrier, _sender(), craft_id)


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()  # 0: the host asking itself.


func _carrier_name() -> String:
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	return String(carrier.name) if carrier else "?"
