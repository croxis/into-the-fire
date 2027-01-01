extends GutTest
## Every RPC of the ship itself and of the nodes every ship has for its own work
## (not its consoles, docks and hangars), with how it is sent. Godot finds
## an RPC by its node's path and its name, so this table is part of the network
## protocol: a client and a server that disagree on it lose each other's
## messages. If you change it on purpose, change the table and raise
## SUPPORTED_PROTOCOL_VERSION (network/network.gd), so older clients are
## refused at login instead.

const SERVER := MultiplayerAPI.RPC_MODE_AUTHORITY  # Only the server sends it.
const ANYONE := MultiplayerAPI.RPC_MODE_ANY_PEER  # A client asks: the server checks who (test_request_audit.gd).
const SURE := MultiplayerPeer.TRANSFER_MODE_RELIABLE
const LOSSY := MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
const LATEST := MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED

## Node path: {RPC: [who may send it, also run by a host calling itself, how]}.
## All on channel 0.
const RPCS := {
	".": {
		&"_have_ship": [ANYONE, false, SURE],
		&"_receive_beam": [SERVER, false, LOSSY],
		&"_receive_entry_ride": [SERVER, false, SURE],
		&"_receive_lost": [SERVER, false, SURE],
		&"_receive_snapshot": [SERVER, false, LOSSY],
		&"_receive_state": [SERVER, false, LATEST],
	},
	"Comms": {
		&"_receive_comms_reply": [SERVER, false, SURE],
		&"_receive_dock_status": [SERVER, false, SURE],
		&"_receive_escort_status": [SERVER, false, SURE],
		&"cancel_docking": [ANYONE, true, SURE],
		&"cancel_escort": [ANYONE, true, SURE],
		&"request_docking": [ANYONE, true, SURE],
		&"request_escort": [ANYONE, true, SURE],
	},
	"Crew": {
		&"_receive_access_view": [SERVER, false, SURE],
		&"request_access_view": [ANYONE, true, SURE],
		&"request_crew_list": [ANYONE, true, SURE],
		&"request_make_captain": [ANYONE, true, SURE],
		&"request_set_access": [ANYONE, true, SURE],
		&"disable_capital_ui": [SERVER, true, SURE],
		&"request_console": [ANYONE, true, SURE],
		&"request_launch": [ANYONE, true, SURE],
		&"request_leave_console": [ANYONE, true, SURE],
		&"request_priority": [ANYONE, true, SURE],
		&"set_camera": [SERVER, true, SURE],
		&"set_capital_ui": [SERVER, true, SURE],
	},
	"Guns": {
		&"_hit_by": [SERVER, false, SURE],
		&"_shot_fired": [SERVER, false, LOSSY],
		&"_shot_hit": [SERVER, false, LOSSY],
		&"_struck": [SERVER, false, LOSSY],
	},
}


func test_every_ship_has_the_same_rpcs_on_the_same_nodes() -> void:
	for id: StringName in Content.registry.ids(&"ship"):
		var ship := Content.instantiate(id) as Ship
		if ship == null:
			continue
		for path: String in RPCS:
			assert_eq(_rpcs_of(ship.get_node_or_null(path)), RPCS[path], "%s, node %s" % [id, path])
		ship.free()


## {RPC: [mode, call_local, transfer mode]} of [param node]'s script.
func _rpcs_of(node: Node) -> Dictionary:
	var script := node.get_script() as Script if node else null
	var out := {}
	var config: Dictionary = script.get_rpc_config() if script else {}
	for rpc: StringName in config:
		var c: Dictionary = config[rpc]
		assert_eq(c.get("channel", 0), 0, "%s: on channel 0" % rpc)
		out[rpc] = [c["rpc_mode"], c["call_local"], c.get("transfer_mode", SURE)]  # Godot's default.
	return out
