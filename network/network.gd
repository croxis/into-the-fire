extends Node

const PROTOCOL := "ITF"
## Raised when a client of an older build could no longer talk to a server of this
## one, or the other way round: they are then refused at login, with a reason.
## Moving or changing an RPC is such a change, as Godot finds it by its node's
## path and its name (test_ship_rpcs.gd).
## 1: v0.2.1. 2: v0.3.0, with every change since: a ship's RPCs moved from the ship to
## its Guns, Comms and Crew nodes (#87); spawn points carry a note and a refusal (#89); a
## pilot's ship state carries the server tick it is from (#100); Babylon 5's bay is "Main
## Docking Bay", and a waiting ship is told how many are ahead.
## 3: v0.4.0. A ship's snapshot is one packed byte array (ShipSnapshots.encode_state), not
## a transform and velocities as Variants: a 0.3.0 client cannot read it.
const SUPPORTED_PROTOCOL_VERSION : int = 3


# Stolen from Bomb demo
# Default game server port. Can be any number between 1024 and 49151.
# Not on the list of registered or common ports as of November 2020:
# https://en.wikipedia.org/wiki/List_of_TCP_and_UDP_port_numbers
const DEFAULT_PORT = 2258

# Max number of players.
const MAX_PEERS = 12

var peer: ENetMultiplayerPeer = null

var players: Players
var player_name := ""
var player_password := ""
var pending := {}
var server_password := ""
var server_name := ""
## Client: the server refused this join and said why (auth_failed). The link
## ends after that, which is no news: server_lost would replace the reason.
var _refused := false
## Server: its key and certificate (DTLS); the certificate goes to clients.
var identity: ServerIdentity
## Client: the server being joined, and the certificate it showed before (null
## on a first join), for remembering it or explaining a failed join.
var _joining_address := ""
var _joining_port := 0
var _joining_pin: X509Certificate
var known_servers_path := KnownServers.DEFAULT_PATH  # Tests use their own.
## Logs this machine's traffic every 5 s, once hosting or joined.
var _traffic := TrafficReport.new()
## Server: logs when its ticks stop for a moment, while anyone is connected.
var _stalls := TickStalls.new()

signal connection_succeeded()
## Client: the server went (it closed, or the link was lost). This machine is
## offline now; its world is still to be taken down (entry: Galaxy.leave_world).
signal server_lost()
signal auth_failed(peer, reason)
## Server: a player logged in and was let in. [param returning]: their name was already in the world.
signal player_joined(player_name: String, returning: bool)
## Server: a logged-in player's connection ended.
signal player_left(player_name: String)
## Client: the server answers, but not with the certificate it showed before
## (KnownServers): the player decides whether to trust it (trust_and_join_again).
signal certificate_changed(server: String)


## Quitting: go offline before the world is freed. Freeing it online sends
## each client a despawn for every spawned node, including nodes that client
## was never told about (fog of war), and it logs an error for each. This node
## comes after Galaxy in entry.tscn, so it leaves the tree first (Godot frees
## children last first). Only detached here, not closed: the spawners would
## still try to send through a closed peer, and closing the encrypted link
## cleanly (or saying goodbye first) makes the client log TLS errors as the
## link shuts while it sends. The peer closes as before, when it is freed.
func _exit_tree() -> void:
	if peer and multiplayer.multiplayer_peer == peer:
		multiplayer.multiplayer_peer = null  # Offline: the spawners send nothing more.


func _ready() -> void:
	NetworkTime.before_tick_loop.connect(_watch_ticks)


func _watch_ticks() -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or multiplayer.get_peers().is_empty():
		_stalls.reset()
		return
	var line := _stalls.tick_loop(Time.get_ticks_usec())
	if line:
		Log.log([line], Log.MessageType.WARNING)


func _process(delta: float) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or enet.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var line := _traffic.tick(enet, delta, multiplayer.get_peers())
	if line:
		if multiplayer.get_peers().is_empty():
			Log.detail(Log.Category.NETWORK, [line])
		else:
			Log.log([line], Log.MessageType.INFO)


# Server
func host_server(new_game_name, new_player_name, port: int=DEFAULT_PORT, s_password:="", p_password:="") -> bool:
	var success := start_server(new_game_name, s_password, port)
	if success:
		player_name = new_player_name
		players.register_player(new_player_name, p_password, multiplayer.get_unique_id())
	return success


func start_server(new_game_name, s_password:="", port: int=DEFAULT_PORT) -> bool:
	server_name = new_game_name
	peer = ENetMultiplayerPeer.new()
	peer.create_server(port, MAX_PEERS)
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		OS.alert("Failed to start multiplayer server.")
		return false
	identity = ServerIdentity.new()
	if not identity.load_or_create() or secure_server(peer, identity) != OK:
		OS.alert("Failed to set up encryption for the multiplayer server.")
		peer.close()
		return false
	configure_server(multiplayer)
	multiplayer.multiplayer_peer = peer
	# Once: a host may leave and host again in the same run (leave).
	_connect_once(multiplayer.peer_authenticating, _authenticating)
	_connect_once(multiplayer.peer_authentication_failed, _auth_failed)
	multiplayer.set_auth_callback(_authenticate_callback)
	_connect_once(multiplayer.peer_connected, on_client_connected)
	_connect_once(multiplayer.peer_disconnected, _player_disconnected)
	Log.log(["Server hosted on port: " + str(port)], Log.MessageType.INFO)
	Log.log(["Server MP ID: ", multiplayer.get_unique_id()], Log.MessageType.INFO)
	server_password = s_password
	return true


func _player_disconnected(client_id):
	Log.log(["Client %d disconnected!" % [client_id]], Log.MessageType.INFO)
	var player := players.find_player_by_netid(client_id)
	var left_name := String(player.name) if player else ""  # Only a logged-in player leaves.
	players.player_disconnect(client_id)
	if not left_name.is_empty():
		player_left.emit(left_name)
	if Array(multiplayer.get_peers()).all(func(id: int) -> bool: return id == client_id):
		_stalls.reset()  # Nobody left: the world may pause at once (EmptyPause), not a stall.


## Server: the multiplayer settings a server runs with, set before its peer.
## No relay between clients: Godot's default forwards a client's RPCs and
## synced values to the other clients, and tells each about the rest. Nothing
## in the game needs a client to reach another, and every path a client can
## send down is one more to check.
static func configure_server(mp: MultiplayerAPI) -> void:
	var scene := mp as SceneMultiplayer
	if scene:
		scene.server_relay = false


## ENet's own default throttle interval (ENET_PEER_PACKET_THROTTLE_INTERVAL; Godot
## doesn't expose it).
const THROTTLE_INTERVAL_MS := 5000


## Keeps a link steady: ENet's packet throttle never slows it. The throttle is
## congestion control for bulk traffic: after one round-trip spike (a long frame
## boarding a ship, the host spawning something) it drops a share of unreliable
## packets on purpose and takes seconds to recover. Our streams are small and
## carry their own redundancy (each input packet repeats the last few), so it
## only cost pilots inputs: holds and skips at every launch. ENet tells the other
## end too, so the server's call covers both directions.
static func steady(link: ENetPacketPeer) -> void:
	if link:
		link.throttle_configure(THROTTLE_INTERVAL_MS, ENetPacketPeer.PACKET_THROTTLE_SCALE, 0)


func on_client_connected(client_id : int):
	Log.log(["Client %d connected!" % [client_id]], Log.MessageType.SUCCESS)


func _authenticating(peer_id):
	Log.log(["Client %d authenticating!" % [peer_id]], Log.MessageType.QUESTION)
	if peer and multiplayer.is_server():
		steady(peer.get_peer(peer_id))

	var dict : Dictionary = {
		&'protocol' : PROTOCOL,
		&'protocol_version' : SUPPORTED_PROTOCOL_VERSION,
		&'hostname' : server_name,
		&'host_token' : "bruh im legit",
		&'content' : Content.registry.signature(),  # The client checks it matches its own.
		&'certificate' : identity.certificate.save_to_string() if identity else "",  # KnownServers.
		}

	var buf:PackedByteArray = var_to_bytes(dict)
	multiplayer.send_auth(peer_id, buf)	


## Fields a client's login must carry, all strings.
const LOGIN_FIELDS: Array[String] = ["client_token", "server_password", "player_name", "player_password"]
const MAX_PLAYER_NAME := 32


## Why [param login] (decoded from a client, so anything at all) is not a usable
## login, or "" when it is. Checks its shape only; passwords are checked later.
static func check_login(login: Variant) -> String:
	if not login is Dictionary:
		return "Malformed login"
	for field in LOGIN_FIELDS:
		if not login.get(field) is String:
			return "Malformed login"
	if not valid_player_name(login.player_name):
		return "Player names are 1 to %d characters, without . : @ / \" %% or spaces at either end" \
				% MAX_PLAYER_NAME
	if not (login as Dictionary).has("content"):
		return "Client too old: it sends no content list"
	var content := ContentRegistry.compare_signatures(Content.registry.signature(), login.content)
	if content:
		return content
	return ""


## Player names become node names under Players and are looked up with
## has_node, so they must not be node paths ("..", "a/b") or contain characters
## Godot strips from node names (. : @ / " %).
static func valid_player_name(player_name: String) -> bool:
	if player_name.is_empty() or player_name.length() > MAX_PLAYER_NAME:
		return false
	if player_name != player_name.strip_edges():
		return false
	return player_name.validate_node_name() == player_name


func _authenticate_callback(peer_id: int, data: PackedByteArray):
	# bytes_to_var never builds objects, but the data can still be any Variant.
	var login: Variant = bytes_to_var(data)
	var message := check_login(login)
	if message:
		_refuse_login(peer_id, message)
		return
	var dict: Dictionary = login
	# Never log the dictionary: it holds passwords.
	Log.log(["Login from peer ", peer_id, " as ", dict.player_name], Log.MessageType.QUESTION)
	var returning := players.is_known(dict.player_name)  # Before check_player registers a new name.
	if dict.client_token != "me2":
		message = "Client untrustworthy"
	elif dict.server_password != server_password:
		message = "Wrong server password"
	elif players.is_logged_in_id(peer_id):
		message = "Player is logged in"
	elif players.is_logged_in_name(dict.player_name):
		message = "Player is logged in with this name"
	elif !players.check_player(dict.player_name, dict.player_password, peer_id):
		message = "Wrong player password"
	if message.length() > 0:
		_refuse_login(peer_id, message)
		return
	var client := peer.get_peer(peer_id)
	if not client:
		Log.log(["There is an error with getting peer", peer_id, peer], Log.MessageType.ERROR)
		return
	client.set_timeout(1000, 4000, 6000)
	Log.log(["Client ", dict.player_name, "authenticated"], Log.MessageType.SUCCESS)
	multiplayer.complete_auth(peer_id)
	player_joined.emit(dict.player_name, returning)


func _refuse_login(peer_id: int, message: String) -> void:
	multiplayer.send_auth(peer_id, var_to_bytes({'error': message}))
	Log.log(["Login refused for peer ", peer_id, ": ", message], Log.MessageType.ERROR)
	await get_tree().create_timer(0.1).timeout
	# The client usually hangs up first, on reading the refusal.
	if peer_id in multiplayer.get_authenticating_peers():
		multiplayer.disconnect_peer(peer_id)


func _auth_failed(client_peer):
	# Server doesn't need a popup. Logging and messaging done in respective functions.
	#auth_failed.emit(client_peer, "")
	pass


## Encrypts everything [param server_peer] sends and receives with DTLS, using
## [param identity]'s key. Logins carry passwords, so they must never cross the
## network in the clear. Call right after create_server.
static func secure_server(server_peer: ENetMultiplayerPeer, identity: ServerIdentity) -> Error:
	return server_peer.host.dtls_server_setup(identity.server_options())


## The client's side of secure_server: call right after create_client, before
## the connection is serviced. With [param pin] (the certificate this server
## showed before, KnownServers) the server must prove it holds that
## certificate's key, or the connection fails. Without one, on a first join,
## nothing is checked. The certificate is self-signed, so its name isn't
## checked either (client_unsafe with a trusted chain still checks the chain).
static func secure_client(client_peer: ENetMultiplayerPeer, server_address: String,
		pin: X509Certificate = null) -> Error:
	return client_peer.host.dtls_client_setup(server_address, TLSOptions.client_unsafe(pin))


## The certificate in a server's details [param info] (checked by
## check_server_info first), or "" when it sent none usable.
static func certificate_in(info: Dictionary) -> String:
	var pem: Variant = info.get("certificate", "")
	return pem if pem is String else ""


# Client
func join_game(ip, port, new_player_name, s_password, p_password):
	# Client Only
	Log.log(["Joining Game: ", ip, ":", port, " as " , new_player_name, " with id: ", multiplayer.get_unique_id()], Log.MessageType.INFO)
	player_name = new_player_name
	peer = ENetMultiplayerPeer.new()
	_refused = false
	server_password = s_password
	player_password = p_password
	# A player may join again after a refusal; connect the signals only once.
	_connect_once(multiplayer.connected_to_server, on_connected)
	_connect_once(multiplayer.connection_failed, on_connection_failed)
	_connect_once(multiplayer.server_disconnected, on_server_disconnected)
	multiplayer.auth_callback = _client_auth_callback
	_joining_address = str(ip)
	_joining_port = int(port)
	_joining_pin = KnownServers.new(known_servers_path).pinned(_joining_address, _joining_port)
	var err = peer.create_client(ip, port)
	if err == OK:
		err = secure_client(peer, ip, _joining_pin)
	if err != OK:
		Log.log(["Failed to join Game: ", ip, ":", port, " as " , new_player_name], Log.MessageType.ERROR)
		return
	multiplayer.multiplayer_peer = peer


func _connect_once(sig: Signal, callable: Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func on_connected():
	# We just connected to a server
	if peer:
		steady(peer.get_peer(1))
	# The login went through, so this password is the one the server takes: the
	# join screen shows it next time. A refused join never gets here.
	PlayerConfig.set_config("player", "server_password", server_password)
	Log.log(["Emit connection_succeeded"], Log.MessageType.INFO)
	connection_succeeded.emit()


func on_connection_failed():
	_go_offline()  # First: a closed peer has no ID for the log's lines.
	var server := KnownServers.key_for(_joining_address, _joining_port)
	var there := _joining_pin != null and await answers(_joining_address, _joining_port)
	# It may hold the certificate and have failed otherwise (full, lost packets).
	var changed := there and not await answers(_joining_address, _joining_port, _joining_pin)
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return  # They joined or hosted something else meanwhile.
	if changed:
		Log.log(["Failed to connect to server: ", server, " has another certificate than before"],
				Log.MessageType.ERROR)
		certificate_changed.emit(server)
		return
	var reason := ("The server at %s answered, but joining it failed. Try again." if there
			else "Could not reach the server at %s.") % server
	Log.log(["Failed to connect to server: ", reason], Log.MessageType.ERROR)
	auth_failed.emit(1, reason)


## Client: whether a server answers at [param address] and [param port], nothing
## sent: one that holds [param pin], or any at all with none. ENet doesn't say why
## a link failed, so this tells a changed certificate from a server that isn't there.
static func answers(address: String, port: int, pin: X509Certificate = null, seconds := 3.0) -> bool:
	var udp := PacketPeerUDP.new()
	var dtls := PacketPeerDTLS.new()
	if udp.connect_to_host(address, port) != OK \
			or dtls.connect_to_peer(udp, address, TLSOptions.client_unsafe(pin)) != OK:
		return false
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while dtls.get_status() == PacketPeerDTLS.STATUS_HANDSHAKING and Time.get_ticks_msec() < end:
		await (Engine.get_main_loop() as SceneTree).process_frame
		dtls.poll()
	var answered := dtls.get_status() == PacketPeerDTLS.STATUS_CONNECTED
	dtls.disconnect_from_peer()
	return answered


## Client: what a player is asked when [param server] shows another certificate.
## The login that follows holds their password, so it must be their choice.
static func certificate_changed_text(server: String) -> String:
	return ("The server at %s is not using the certificate it had when you last joined.\n\n"
			+ "This is normal if its host moved it to another computer or set it up again. If you didn't"
			+ " expect it, ask the host first: someone could be pretending to be this server, and joining"
			+ " would send them your password.") % server


## Client: the player trusts the server's new certificate: forgets the old one
## and joins again, which remembers the new one.
func trust_and_join_again() -> void:
	KnownServers.new(known_servers_path).forget(_joining_address, _joining_port)
	join_game(_joining_address, _joining_port, player_name, server_password, player_password)


func on_server_disconnected():
	Log.log(["Disconnected from server"], Log.MessageType.INFO)
	_go_offline()
	peer = null
	if _refused:
		_refused = false
		return
	server_lost.emit()


## Leaves the game this machine hosts or joined (a listen host's Menu): offline
## first, so the spawners send nothing as its world is taken down
## (Galaxy.leave_world, after this). The link closes as the peer is freed: no
## goodbye (see _exit_tree); clients see their server go.
func leave() -> void:
	Log.log(["Leaving the game"], Log.MessageType.INFO)
	_go_offline()
	peer = null
	# A server's handlers go: this machine may join another game next, where
	# _authenticating would answer that server as if it were one.
	for pair in [[multiplayer.peer_authenticating, _authenticating],
			[multiplayer.peer_authentication_failed, _auth_failed],
			[multiplayer.peer_connected, on_client_connected],
			[multiplayer.peer_disconnected, _player_disconnected]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])


## A closed ENet peer left in place still counts as a peer, and asking it
## anything (is_server, get_unique_id) logs an error. Back to how the game
## boots: offline, where this machine is its own server (ID 1).
func _go_offline() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


## Client: why the server's details [param info] (from the network, so
## anything at all) rule out joining, or "": a refusal it sent, another
## protocol or version, or other content than [param our_content]
## (ContentRegistry.signature).
static func check_server_info(info: Variant, our_content: Array) -> String:
	if not info is Dictionary:
		return "Malformed server details"
	var dict: Dictionary = info
	if dict.has("error"):
		return str(dict["error"])
	if dict.get("protocol") != PROTOCOL:
		return "Server protocol mismatch"
	if not dict.get("protocol_version") is int:
		return "Malformed server details"
	if dict["protocol_version"] > SUPPORTED_PROTOCOL_VERSION:
		return "Server protocol version too new"
	if dict["protocol_version"] < SUPPORTED_PROTOCOL_VERSION:
		return "Server protocol version too old"
	if dict.get("host_token") != "bruh im legit":
		return "Server untrustworthy"
	return ContentRegistry.compare_signatures(our_content, dict.get("content"))


## CLIENT GETS SERVER's QUERY and SENDS REPLY
func _client_auth_callback(client_id: int, buf : PackedByteArray):
	var info: Variant = bytes_to_var(buf)  # From the network: anything at all, checked below.
	Log.log(["_auth_callback recieved data from PID ", client_id], Log.MessageType.QUESTION)
	var error_msg := check_server_info(info, Content.registry.signature())
	if error_msg.length() > 0:
		Log.log(error_msg, Log.MessageType.PANIC)
		_refused = true
		peer.disconnect_peer(1)
		auth_failed.emit(1, error_msg)
		return
	# First join: remember the certificate, so later joins check it. A pinned
	# one was already checked by the DTLS handshake.
	if _joining_pin == null and _joining_address:
		if KnownServers.new(known_servers_path).remember(_joining_address, _joining_port, certificate_in(info)):
			Log.log(["Remembered the certificate of ", KnownServers.key_for(_joining_address, _joining_port)],
					Log.MessageType.INFO)
		else:
			Log.log(["The server sent no usable certificate; it won't be checked next time"],
					Log.MessageType.WARNING)

	var dict := {
			'client_token' : "me2",
			'server_password': server_password,
			'player_name' : player_name,
			'player_password': player_password,
			'content': Content.registry.signature(),  # The server checks it matches its own.
		}

	buf = var_to_bytes(dict)
	multiplayer.send_auth(1, buf)
	multiplayer.complete_auth(1)


func _refuse(server_peer, p_msg:=""):
	multiplayer.disconnect_peer(server_peer)
	pending.erase(server_peer)
	_auth_failed(server_peer)
	auth_failed.emit(server_peer, p_msg)


func _on_main_menu_join_game(ip, port, p_name, s_password, p_password):
	join_game(ip, port, p_name, s_password, p_password)
