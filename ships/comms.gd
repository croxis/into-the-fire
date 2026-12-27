class_name Comms
extends Node
## A ship's comms (Ship.comms): what a player asks of it from their own ship (to
## dock with it, to be escorted by it), and the answers to the players aboard it.
## Every ship has one; a request goes to the Comms of the ship asked, its answer
## comes through that of the ship asking.
##
## A request is checked on the server against its sender, from the connection.
## Answers go only to players aboard (Ship.tell_players), never to all.
## A plain Node, not a SpaceObjectComponent: it has no state to sync each tick.

## Client: what a carrier's deck last said about the ship docking
## (_receive_dock_status); empty when nothing.
var dock_status := {}
var dock_status_usec := 0  # When it came.
## Client: the last comms answer that isn't about docking (_receive_comms_reply).
var reply := ""
var reply_usec := 0  # When it came.
## Client: the station or carrier (its ship_id) whose fighters escort this ship at
## its player's request (_receive_escort_status); 0 for none.
var escort_from := 0

var _ship: Ship


func _enter_tree() -> void:
	_ship = get_parent() as Ship


## Server: shows [param text] to every player aboard (CommsReplyLabel).
func tell(text: String) -> void:
	_ship.tell_players(_receive_comms_reply, text)


## A player asks this carrier, by comms (deck control slice 3), to dock the
## ship they pilot (DockingPolicy.piloted_by). Who asks comes from the
## connection; the request goes through DockingPolicy.request_refusal, then
## DeckControl.request_dock (queued, or cleared for a bay). They hear back
## through _receive_dock_status.
@rpc("any_peer", "call_local", "reliable")
func request_docking() -> void:
	if not multiplayer.is_server():
		return
	var asker := _ship._sender_character()
	var ship := DockingPolicy.piloted_by(asker)  # Only a ship's pilot asks for it.
	if ship == null or ship == _ship:
		return
	var why := DockingPolicy.request_refusal(_ship, ship)
	if why:
		DeckControl.tell(ship, {"state": "refused", "carrier": _ship.ship_id, "reason": why})
		Log.log([asker.name, " asks ", _ship.name, " to dock: ", why], Log.MessageType.INFO)
		return
	_ship.deck.request_dock(ship)
	_ship.deck.tell_pilots()


## A player withdraws their ship's docking request or clearance here.
@rpc("any_peer", "call_local", "reliable")
func cancel_docking() -> void:
	if not multiplayer.is_server():
		return
	var ship := DockingPolicy.piloted_by(_ship._sender_character())
	if ship == null or ship == _ship:
		return
	_ship.deck.release(ship)
	_ship.deck.tell_pilots()


## Client: what the deck of carrier ship_id [code]status.carrier[/code] says
## about this ship docking (DeckControl.status_of, or "refused" with a reason);
## the HUD's status line and bay marker read it.
@rpc("authority", "call_remote", "reliable")
func _receive_dock_status(status: Dictionary) -> void:
	# One slot for all carriers: another carrier having nothing to say doesn't
	# end a request or clearance here.
	if status.get("state") == "none" and dock_status.get("carrier", -1) != status.get("carrier") \
			and dock_status.get("state", "") in ["waiting", "cleared"]:
		return
	dock_status = status
	dock_status_usec = Time.get_ticks_usec()


## Client: a one-line answer by comms to a request from this ship that isn't
## about docking (a jump gate's refusal); the HUD's CommsReplyLabel shows it.
@rpc("authority", "call_remote", "reliable")
func _receive_comms_reply(text: String) -> void:
	reply = text
	reply_usec = Time.get_ticks_usec()


## A player asks this station or carrier, by comms, to escort the ship they pilot
## (EscortRequest). Who asks comes from the connection. They hear back through
## _receive_escort_status.
@rpc("any_peer", "call_local", "reliable")
func request_escort() -> void:
	var asker := _ship._sender_character() if multiplayer.is_server() else null
	var ship := DockingPolicy.piloted_by(asker)
	if ship:
		EscortRequest.ask(_ship.galaxy, _ship, ship, asker)


## A player sends the escort of the ship they pilot back here.
@rpc("any_peer", "call_local", "reliable")
func cancel_escort() -> void:
	var ship := DockingPolicy.piloted_by(_ship._sender_character()) if multiplayer.is_server() else null
	if ship:
		EscortRequest.dismiss(_ship.galaxy, _ship, ship)


## Client: whose escort this ship has now, and a line about it (EscortRequest.tell).
@rpc("authority", "call_remote", "reliable")
func _receive_escort_status(status: Dictionary) -> void:
	escort_from = status.from
	_receive_comms_reply(status.text)
