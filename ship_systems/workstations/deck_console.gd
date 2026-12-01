class_name DeckControlCapability
extends ConsoleCapability
## A console's deck control (deck control slice 2, owner 2026-11-30): a player
## sitting here decides the carrier's docking and launch traffic (DeckControl,
## Ship.deck: approve, deny, reorder); an NPC here, or nobody, leaves it
## automatic. No system node: it works the ship's DeckControl.
##
## Netcode: the server sends the controller what the deck looks like after each
## deck update, when it changed (send_view -> view_changed on their client, for
## the HUD); the controller's buttons come back as command, an any_peer RPC
## the server checks: only the player seated at this console is heard, and ids
## only pick from the server's own queues.

## Client: the deck as last sent (DeckControl.view), for the HUD.
signal view_changed(view: Dictionary)

var view := {}
var _sent_hash := 0


## The console's carrier, or null.
func carrier() -> Ship:
	var console := get_parent() as Console
	return console.ship() if console else null


## Server: sends [param deck_view] to a player seated here, when it changed.
func send_view(deck_view: Dictionary) -> void:
	var console := get_parent() as Console
	var c := console.occupant if console else null
	if c == null or not c.is_player() or not c.player_connected:
		_sent_hash = 0  # The next controller gets the view at once.
		return
	var h := var_to_str(deck_view).hash()
	if h == _sent_hash:
		return
	_sent_hash = h
	if c._plays_here():
		_receive_view(deck_view)  # The host's own player.
	elif c.multiplayer_id in multiplayer.get_peers():
		_receive_view.rpc_id(c.multiplayer_id, deck_view)


@rpc("authority", "call_remote", "reliable")
func _receive_view(deck_view: Dictionary) -> void:
	view = deck_view
	view_changed.emit(deck_view)


## Client: asks the server to [param action] ("approve_dock", "deny_dock",
## "up", "down", "approve_launch", "deny_launch") ship or pilot [param id].
func ask(action: String, id: int) -> void:
	command.rpc_id(1, action, id)


@rpc("any_peer", "call_local", "reliable")
func command(action: String, id: int) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var ship := carrier()
	var who := ship._requesting_character() if ship else null
	var console := get_parent() as Console
	if who == null or console == null or not who in console.occupants:
		return  # Only the player seated here.
	var why := apply(action, id)
	if why:
		Log.log([who.name, " at deck control: ", action, " ", id, ": ", why], Log.MessageType.INFO)


## Server: carries out [param action] on [param id] (see ask). Why not, or "".
func apply(action: String, id: int) -> String:
	var ship := carrier()
	if ship == null:
		return "no carrier"
	var deck := ship.deck
	var why := ""
	match action:
		"approve_dock":
			why = deck.approve_dock(id)
		"deny_dock":
			why = deck.deny_dock(id)
		"up":
			why = deck.move_dock(id, -1)
		"down":
			why = deck.move_dock(id, 1)
		"approve_launch":
			why = deck.approve_launch(id)
		"deny_launch":
			why = deck.deny_launch(id)
		_:
			why = "no such action"
	send_view(deck.view())
	return why
