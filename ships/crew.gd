class_name ShipCrew
extends Node
## The people aboard a ship (Ship.crew): its children are its characters. Also
## what a player aboard asks of the ship (to launch, to sit at a console, a
## priority target, its captain and who has access), and the view and HUD the
## server gives them.
##
## A request is checked on the server against its sender, from the connection
## (Ship._requesting_character: null unless they are aboard).

@export var max_crew := 1  ## It is important to include the number of stations on the ship.
## unless you want more stations than crew.

## Client and host: what the captain's access is aboard, as last sent
## (ShipCaptain.view); the console list's Access section reads it.
var access_view := {}

var _ship: Ship


func _enter_tree() -> void:
	_ship = get_parent() as Ship


## Crew only ever arrive through the ship's CrewMultiplayerSpawner
## (Ship.spawn_crew), never by add_child or reparenting: a spawner only tracks
## nodes it spawned, so a character moved in from elsewhere would not exist on
## clients (docking did this until 2026-11-27).


## Takes [param character] off this ship (out of its console first), without
## freeing it. Returns it, or null when it isn't aboard.
func remove_passenger(character: Character) -> Character:
	if character == null or character.get_parent() != self:
		return null
	if character.current_console:
		character.current_console.vacate(character)  # Only it: others may share the console.
	remove_child(character)
	return character


func _on_child_exiting_tree(node: Node) -> void:
	pass


# What a player aboard sees ----------------------------------------------------

## Server: [param peer] looks through the ship's own camera.
func show_view(peer: int) -> void:
	_send(peer, set_camera)


## Server: [param peer], a passenger, gets the passenger HUD if the ship has one.
func show_passenger_hud(peer: int) -> void:
	_send(peer, set_capital_ui)


## Server: [param peer] left the ship, and its passenger HUD goes.
func hide_passenger_hud(peer: int) -> void:
	_send(peer, disable_capital_ui)


## Only to a client that has the ship (as Ship.tell_player), or the host itself.
func _send(peer: int, method: Callable) -> void:
	if peer == multiplayer.get_unique_id() or _ship.interest.is_held_by(peer):
		method.rpc_id(peer)


## Client: looks through the ship's own camera (Ship.passenger_camera).
@rpc("call_local")
func set_camera():
	Log.log(["Setting Camera"], Log.MessageType.QUESTION)
	if _ship.passenger_camera == null:  # Fighters have none (no camera_path): keep the view as it is.
		return
	_ship.passenger_camera.far = 30000
	_ship.passenger_camera.near = 0.3
	_ship.passenger_camera.current = true


## Sent by the server to a player who boards this ship. Passengers on a capital
## ship or station get the passenger HUD (Launch), drawn in the main window.
@rpc("call_local")
func set_capital_ui():
	Log.log(["Is capital or station?", _ship.is_capital, ", ", _ship.is_station], Log.MessageType.INFO)
	if not _ship.galaxy:
		return
	if _ship.is_capital or _ship.is_station:
		_ship.galaxy.hud.show_passenger(_ship, ask_launch)
	else:
		_ship.galaxy.hud.hide_passenger(_ship)


## Sent to a player who leaves it: no passenger HUD any more.
@rpc("call_local")
func disable_capital_ui():
	if _ship.galaxy:
		_ship.galaxy.hud.hide_passenger(_ship)


# What a player aboard asks ----------------------------------------------------

## Client: the passenger HUD's Launch, and that of a ready room with no picker.
func ask_launch() -> void:
	Log.log(["Asking to launch from ", _ship.name], Log.MessageType.INFO)
	request_launch.rpc_id(1)


## A client asks to launch from this ship (ShipLaunch). It carries no IDs on
## purpose: the server works out who asked from the connection, so nobody can
## launch someone else (or an NPC) by sending their ID.
@rpc("any_peer", "call_local")
func request_launch() -> void:
	if not multiplayer.is_server() or _ship.galaxy == null:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = multiplayer.get_unique_id()  # The host asking itself.
	ShipLaunch.request(_ship, sender)


## A client asks to sit at console [param console_path] (relative to this
## ship) aboard it (consoles slice 1). Like request_launch, who asks comes from
## the connection; the path is only a name, checked to be a console of this
## ship, and Console.take checks the rest (aboard, side, rank, seats).
@rpc("any_peer", "call_local", "reliable")
func request_console(console_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	var character := _ship._requesting_character()
	var console := _own_console(console_path)
	if character == null or console == null:
		return
	var why := console.take(character)
	Log.log([character.name, " asks for ", console.name, ": ", why if why else "seated"],
			Log.MessageType.INFO if why.is_empty() else Log.MessageType.WARNING)


## A client asks to leave the console it sits at aboard this ship.
@rpc("any_peer", "call_local", "reliable")
func request_leave_console() -> void:
	if not multiplayer.is_server():
		return
	var character := _ship._requesting_character()
	if character and character.current_console and character.current_console.ship() == _ship:
		character.current_console.vacate(character)


## The Console at [param path] under the ship's Consoles node, or null (a path
## that leads anywhere else is refused).
func _own_console(path: NodePath) -> Console:
	var consoles := _ship.get_node_or_null("Consoles")
	if consoles == null or path.is_empty() or path.is_absolute():
		return null
	var node := _ship.get_node_or_null(path) as Console
	return node if node and consoles.is_ancestor_of(node) else null


## A commander names the ship's priority target (Ship.priority_target_id), or
## clears it with 0 (PriorityIndicator). The sender must be aboard, seated at a
## console with a CommandCapability, and the target a ship their side's sensor
## picture holds (FogOfWar.view_of: what their client is told about, so whatever
## they can select), not only what this ship detects: a station's own sensors
## miss its quiet patrol (playtest 2026-12-03). Who asks comes from the
## connection; the ID is checked here.
@rpc("any_peer", "call_local", "reliable")
func request_priority(target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var character := _ship._requesting_character()
	var console := character.current_console if character else null
	if console == null or console.ship() != _ship or console.get_capability(CommandCapability) == null:
		return
	var target: Ship = null
	if target_id != 0:
		var picture: Dictionary = _ship.galaxy.fog.view_of(character)["picture"]
		var here := System.find_for(_ship)
		for s in picture:
			if is_instance_valid(s) and s is Ship and s.ship_id == target_id and s != _ship \
					and System.find_for(s) == here:
				target = s
				break
		if target == null:
			Log.log([character.name, " names no priority target: ", target_id, " is not known to their side"],
					Log.MessageType.WARNING)
			return
	_ship.priority_target_id = target.ship_id if target else 0
	Log.log([character.name, " sets the priority target of ", _ship.name, " to ",
			target.name if target else "none"], Log.MessageType.INFO)


# Captain and access (ShipCaptain) ----------------------------------------------

## A client aboard asks to be shown who is captain and the access
## (ShipCaptain.view), answered to that peer only. Who asks comes from the
## connection.
@rpc("any_peer", "call_local", "reliable")
func request_access_view() -> void:
	if not multiplayer.is_server():
		return
	var character := _ship._requesting_character()
	if character:
		_ship.tell_player(character, _receive_access_view, ShipCaptain.view(_ship, character))


## The captain asks to set who may use the consoles ([param access], a
## ShipOwnership.Access; [param min_rank] under RANK). ShipCaptain checks the
## sender is captain and the values; every player aboard is shown the change.
@rpc("any_peer", "call_local", "reliable")
func request_set_access(access: int, min_rank: int) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_access(_ship, c, access, min_rank))


## The captain asks to put [param id] (a pilot ID) on the crew list
## ([param on]) or take them off; [param player]: [param id] is a player ID
## (ShipCaptain.set_crew).
@rpc("any_peer", "call_local", "reliable")
func request_crew_list(id: int, on: bool, player := false) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_crew(_ship, c, id, on, player))


## The captain, or the faction's leader, asks to make [param pilot_id] captain.
@rpc("any_peer", "call_local", "reliable")
func request_make_captain(pilot_id: int) -> void:
	if multiplayer.is_server():
		_access_change(func(c: Character) -> String: return ShipCaptain.set_captain(_ship, c, pilot_id))


## Server: runs [param change] for the sender's character aboard; on success
## shows every player aboard the new view, else tells the sender why not.
func _access_change(change: Callable) -> void:
	var character := _ship._requesting_character()
	if character == null:
		return
	var why: String = change.call(character)
	if why:
		Log.log([character.name, " asks to change access aboard ", _ship.name, ": ", why], Log.MessageType.WARNING)
		_ship.tell_player(character, _receive_access_view, ShipCaptain.view(_ship, character))
		return
	for c in _ship.get_crew():  # Each their own: it says only whether they lead.
		if c.is_player():
			_ship.tell_player(c, _receive_access_view, ShipCaptain.view(_ship, c))


@rpc("authority", "call_remote", "reliable")
func _receive_access_view(view: Dictionary) -> void:
	access_view = view
	if not multiplayer.is_server():
		ShipCaptain.apply_view(_ship, view)  # The server's ownership is the real one.
