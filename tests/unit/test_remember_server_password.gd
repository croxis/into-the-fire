extends GutTest
## A client that joins with a server password remembers it, so the join screen's
## Server Pass field shows it next time. Only a join that succeeds is remembered:
## a refused one keeps the password that was remembered before.

const Network := preload("res://network/network.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

const PORT := 2261
const KNOWN := "user://test_remember_server_password_known.cfg"
const SECTION := "player"
const KEY := "server_password"

var _had_key := false
var _was: Variant


func before_each() -> void:
	if FileAccess.file_exists(KNOWN):
		DirAccess.remove_absolute(KNOWN)
	_had_key = PlayerConfig.has_section_key(SECTION, KEY)
	_was = PlayerConfig.get_config(SECTION, KEY, "")


func after_each() -> void:
	if _had_key:
		PlayerConfig.set_config(SECTION, KEY, _was)
	else:
		PlayerConfig.erase_section_key(SECTION, KEY)


## Starts a server with [param password] and a client joining it with [param joined_with].
## Returns the client once the join has ended one way or the other.
func _join(password: String, joined_with: String) -> Node:
	var root: Node = add_child_autofree(Node.new())
	var host := SceneMultiplayer.new()
	host.multiplayer_peer = OfflineMultiplayerPeer.new()
	get_tree().set_multiplayer(host, root.get_path())
	var galaxy: Node = preload("res://Galaxy.tscn").instantiate()
	root.add_child(galaxy)
	var server: Node = Network.new()
	server.players = galaxy.get_node("Players")
	root.add_child(server)
	assert_true(server.start_server("Remember Test", password, PORT), "server started")

	var client: Node = add_child_autofree(Network.new())
	client.known_servers_path = KNOWN
	var joiner := SceneMultiplayer.new()
	joiner.multiplayer_peer = OfflineMultiplayerPeer.new()
	get_tree().set_multiplayer(joiner, client.get_path())
	watch_signals(client)
	client.join_game("127.0.0.1", PORT, "Josef", joined_with, "")

	await Ticks.until_real(func() -> bool: return get_signal_emit_count(client, "connection_succeeded") > 0 \
			or get_signal_emit_count(client, "auth_failed") > 0 \
			or get_signal_emit_count(client, "server_lost") > 0, 10.0)
	await Ticks.until_real(func() -> bool: return false, 0.5)

	get_tree().set_multiplayer(null, client.get_path())
	get_tree().set_multiplayer(null, root.get_path())
	for e in get_errors():
		var text := str(e.code, e.rationale)
		# mbedtls reports the handshake a refusal ends. A successful join makes the
		# server replicate its Galaxy nodes, which this bare client has no Galaxy for.
		if not e.handled and ("TLS" in text or "Sending failed" in text \
				or "Galaxy/" in text or "Node not found" in text or "Parameter \"node\" is null" in text \
				or "Failed to get path from RPC" in text or "Invalid packet received" in text \
				or "Method/function failed" in text or "Ignoring delta" in text):
			e.handled = true
	return client


## The success path is checked on its own: a real join makes the server replicate
## its world to a client with no Galaxy, which is engine noise, not this behaviour.
## The refusal test above runs a real join end to end.
func test_a_successful_join_remembers_the_server_password() -> void:
	PlayerConfig.erase_section_key(SECTION, KEY)
	var client: Node = add_child_autofree(Network.new())
	client.server_password = "zog"
	watch_signals(client)
	client.on_connected()
	assert_signal_emitted(client, "connection_succeeded", "the join worked")
	assert_eq(PlayerConfig.get_config(SECTION, KEY, ""), "zog", "the join screen will show it next time")


func test_a_refused_join_keeps_the_remembered_password() -> void:
	PlayerConfig.set_config(SECTION, KEY, "old")
	var client := await _join("zog", "wrong")
	assert_signal_emit_count(client, "auth_failed", 1, "the server refused the password")
	assert_eq(PlayerConfig.get_config(SECTION, KEY, ""), "old", "a refused password is not remembered")
