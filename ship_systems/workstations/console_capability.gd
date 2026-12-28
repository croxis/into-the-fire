extends Node
class_name ConsoleCapability
@export var system_node_path: NodePath
@export var behavior_tree: BehaviorTree

var system: Node


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	system = get_node_or_null(system_node_path)


func is_available() -> bool:
	# Server-authoritative: system must exist, be powered, and not destroyed
	if system == null or not is_instance_valid(system):
		return false
	if system.has_method("is_operational"):
		return system.is_operational()
	return true


# Override in subclasses to expose domain-specific actions
func execute(command: String, args: Dictionary = {}) -> Variant:
	if system == null:
		push_error("Capability %s has no system bound" % name)
		return null
	if system.has_method(command):
		return system.callv(command, args.values())
	return null


## Whether anyone may sit at its console: a visitor not hostile to the ship's side
## too, whatever its captain's access allows (Console.refusal). The ready room,
## the ship vendor and the Trade console are; a console that works the ship never is.
func is_public() -> bool:
	return false


## Server: the player on [param peer] when they sit at this console, else null.
## Requests find who asks with it, from the connection.
func seated(peer: int) -> Character:
	var console := get_parent() as Console
	var here := console.ship() if console else null
	var galaxy := here.galaxy if here else null
	if galaxy == null:
		return null
	var player: Player = galaxy.get_node("Players").find_player_by_netid(peer)
	var who := galaxy.zones.player_character(player.player_id) if player else null
	if who == null or who.current_ship != here or who.current_console != console:
		return null
	return who


## The peer whose RPC is running; our own when the host asks itself.
func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()
