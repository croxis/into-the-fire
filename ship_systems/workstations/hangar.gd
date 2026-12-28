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
## Buying and selling ships is the ship vendor's (ShipVendorCapability).

## Client: the server sent the stored ships we may take (choices).
signal choices_changed(rows: Array)

## Client: the last list the server sent: {id, content_id, condition, hangar}, oldest
## first; id 0 is a new ship (a carrier without a kept one, ShipLaunch.choices_for).
## A row of our own ship has yours, one assigned to us assigned.
var choices: Array = []
## Client: why we can't launch now: the fighter assigned to us isn't among them (AssignedFighter.ensure),
## our launch waits (DeckControl.launch_wait), or there is no ship for us. "" when we can.
var note := ""


func is_public() -> bool:
	return true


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


## A client asks for the stored ships it may take. Answered to that peer only,
## and only when its player sits here (ships_for_peer).
@rpc("any_peer", "call_local", "reliable")
func request_ships() -> void:
	if not multiplayer.is_server():
		return
	_send_choices(_sender())


## Server: the stored ships they may take, to the player on [param peer] alone,
## when they sit here.
func _send_choices(peer: int) -> void:
	var who := seated(peer)
	var none := AssignedFighter.ensure((get_parent() as Console).ship(), who) if who else ""
	var rows: Variant = ships_for_peer(peer)
	if rows == null:
		return
	var carrier := (get_parent() as Console).ship()
	if none == "":
		none = carrier.deck.launch_wait(who)
	if none == "" and (rows as Array).is_empty():
		none = ShipLaunch.in_words(String(ShipLaunch.pick_craft(carrier, who).get("why", "")))
		none = none.left(1).to_upper() + none.substr(1)
	if peer == multiplayer.get_unique_id():
		_receive_ships(rows, none)  # The host's own player.
	elif peer in multiplayer.get_peers():
		_receive_ships.rpc_id(peer, rows, none)


## Server: the rows for the player on [param peer] (ShipLaunch.choices_for),
## or null when no player of that peer sits at this console: a list goes only
## to a player aboard, in the ready room.
func ships_for_peer(peer: int) -> Variant:
	var who := seated(peer)
	if who == null:
		return null
	var carrier := (get_parent() as Console).ship()
	var rows := ShipLaunch.choices_for(carrier, who, carrier.galaxy.ids)
	Log.log(["Hangar choices for ", who.name, " on ", carrier.name, ": ", rows.size()], Log.MessageType.INFO)
	return rows


@rpc("authority", "call_remote", "reliable")
func _receive_ships(rows: Array, why_none: String) -> void:
	choices = rows
	note = why_none
	Log.log(["Hangar choices from ", _carrier_name(), ": ", rows.size()], Log.MessageType.INFO)
	choices_changed.emit(rows)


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


## A stored ship's row as players read it: its type, condition and the hangar
## it launches from ("Aurora Starfury  #12  100%  Cobra Bay Hangar"), or a new ship.
static func row_text(row: Dictionary) -> String:
	var kind := type_name(row.content_id)
	if int(row.id) == 0:
		return "%s (new)" % kind
	var text := "%s  #%d  %d%%" % [kind, int(row.id), roundi(float(row.condition) * 100.0)]
	var hangar := String(row.get("hangar", ""))
	return text + ("  " + hangar if hangar else "")


## Ship type [param content_id] as players read it ("Aurora Starfury").
static func type_name(content_id: StringName) -> String:
	return String(content_id).get_slice(":", 1).capitalize()


func _carrier_name() -> String:
	var console := get_parent() as Console
	var carrier := console.ship() if console else null
	return String(carrier.name) if carrier else "?"
