class_name SpaceObjectComponent
extends Node3D
## A part of a SpaceObject that gives it an ability: a child node at any depth
## (owner, 2026-12-03: stations and gates are SpaceObject scenes built from these).
##
## The rules every component keeps:
## - Found by type, once, in scene order (SpaceObject.components): the order is
##   the same on every machine, so a component can be named by its place.
## - Its state for clients goes in get_state / apply_state. SpaceObject gathers
##   it into component_state, a spawn and on-change property of the object's
##   synchronizer: sent only to clients that know the object (fog of war), and
##   fresh to one that comes to know it later. State is what is true now (say
##   "opening since tick 1200"), never an event to replay.
## - Anything else sent to clients goes only to watchers(), never .rpc() to all:
##   a client that doesn't know the object has no such node.
## - The server decides. A request from a client (an any_peer RPC) is checked on
##   the server against its sender, multiplayer.get_remote_sender_id(), never
##   against IDs in its arguments.

## The object this is part of: the nearest SpaceObject above it.
var object: SpaceObject


func _enter_tree() -> void:
	object = SpaceObject.owning(self)


## Its state for clients, or null for none. Small, plain values (numbers,
## strings, arrays, dictionaries): sent whenever it changes. Once it has a
## state it keeps one: a component that goes back to null is left out of
## component_state, and clients keep the last state they had.
func get_state() -> Variant:
	return null


## Clients: [param state] from the server's get_state.
func apply_state(_state: Variant) -> void:
	pass


## Server, inside an any_peer RPC: the character of the player whose peer sent
## it (the host's own when it asks itself), or null. From the connection, never
## from arguments.
func sender_character() -> Character:
	var galaxy := object.galaxy if object else null
	if galaxy == null:
		return null
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = multiplayer.get_unique_id()
	var player: Player = galaxy.get_node("Players").find_player_by_netid(sender)
	return galaxy.zones.player_character(player.player_id) if player else null


## Server: the peers that know its object (fog of war), to send to.
func watchers() -> Array[int]:
	var out: Array[int] = []
	if object == null or object.galaxy == null or not multiplayer.has_multiplayer_peer():
		return out
	for peer in multiplayer.get_peers():
		if object.galaxy.interest.knows(peer, object):
			out.append(peer)
	return out
