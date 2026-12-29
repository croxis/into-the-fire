extends GutTest
## A player who types the wrong server password is told so: the reason is the
## one the server gave, and it is the last thing the join shows (entry.gd
## shows the auth_failed reason in a dialog; server_lost would replace it).
const Network := preload("res://network/network.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

const PORT := 2299
const KNOWN := "user://test_login_refusal_known.cfg"


func before_each() -> void:
	if FileAccess.file_exists(KNOWN):
		DirAccess.remove_absolute(KNOWN)


func test_a_wrong_server_password_is_the_reason_shown() -> void:
	var root: Node = add_child_autofree(Node.new())
	var host := SceneMultiplayer.new()
	host.multiplayer_peer = OfflineMultiplayerPeer.new()
	get_tree().set_multiplayer(host, root.get_path())
	var galaxy: Node = preload("res://Galaxy.tscn").instantiate()
	root.add_child(galaxy)
	var server: Node = Network.new()
	server.players = galaxy.get_node("Players")
	root.add_child(server)
	assert_true(server.start_server("Refusal Test", "zog", PORT), "server started")

	var client: Node = add_child_autofree(Network.new())
	client.known_servers_path = KNOWN
	var joiner := SceneMultiplayer.new()
	joiner.multiplayer_peer = OfflineMultiplayerPeer.new()
	get_tree().set_multiplayer(joiner, client.get_path())
	watch_signals(client)
	client.join_game("127.0.0.1", PORT, "Josef", "wrong", "")

	await Ticks.until_real(func() -> bool: return get_signal_emit_count(client, "auth_failed") > 0 \
			or get_signal_emit_count(client, "server_lost") > 0 \
			or get_signal_emit_count(client, "certificate_changed") > 0, 10.0)
	# The refusal may arrive a moment after the link closes; let the handshake settle.
	await Ticks.until_real(func() -> bool: return false, 0.5)

	assert_signal_emit_count(client, "auth_failed", 1)
	var params: Array = get_signal_parameters(client, "auth_failed")
	assert_eq(params[1], "Wrong server password", "the reason the server gave is the one shown")
	assert_signal_not_emitted(client, "server_lost", "the connection's end does not replace it")
	assert_signal_not_emitted(client, "connection_succeeded")

	get_tree().set_multiplayer(null, client.get_path())
	get_tree().set_multiplayer(null, root.get_path())
	for e in get_errors():  # mbedtls reports the handshake the refusal ends.
		if not e.handled and ("TLS" in str(e.code, e.rationale) or "Sending failed" in str(e.code, e.rationale)):
			e.handled = true
