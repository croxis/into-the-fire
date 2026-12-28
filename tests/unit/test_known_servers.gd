extends GutTest
## KnownServers: the certificate each server showed the first time this client
## joined it (trust on first use), and the DTLS check against it.
const Network := preload("res://network/network.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

const PATH := "user://test_known_servers.cfg"
const DIR := "user://test_known_servers_identity"
const PORT := 2298

var identity: ServerIdentity


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	identity = ServerIdentity.new()
	identity.load_or_create(DIR)


func before_each() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)


func _pem() -> String:
	return identity.certificate.save_to_string()


func test_a_server_never_joined_has_no_certificate() -> void:
	assert_null(KnownServers.new(PATH).pinned("10.0.0.1", 2258))


func test_remembers_a_certificate_between_runs() -> void:
	assert_true(KnownServers.new(PATH).remember("10.0.0.1", 2258, _pem()))
	var pin := KnownServers.new(PATH).pinned("10.0.0.1", 2258)
	assert_not_null(pin)
	assert_eq(pin.save_to_string(), _pem())


func test_each_address_and_port_is_its_own_server() -> void:
	var known := KnownServers.new(PATH)
	known.remember("10.0.0.1", 2258, _pem())
	assert_null(known.pinned("10.0.0.1", 2259))
	assert_null(known.pinned("10.0.0.2", 2258))


func test_refuses_something_that_is_not_a_certificate() -> void:
	var known := KnownServers.new(PATH)
	assert_false(known.remember("10.0.0.1", 2258, "hello"))
	assert_false(known.remember("10.0.0.1", 2258, 42))
	assert_null(known.pinned("10.0.0.1", 2258))


func test_server_details_carry_its_certificate() -> void:
	var info := {"certificate": _pem()}
	assert_eq(Network.certificate_in(info), _pem())
	assert_eq(Network.certificate_in({}), "")
	assert_eq(Network.certificate_in({"certificate": 7}), "")


func test_the_pinned_certificate_lets_a_client_in() -> void:
	assert_eq(await _connect_with(identity.certificate), MultiplayerPeer.CONNECTION_CONNECTED)


func test_another_certificate_keeps_a_client_out() -> void:
	var other := ServerIdentity.new()
	var other_dir := DIR + "_other"
	DirAccess.make_dir_recursive_absolute(other_dir)
	for f in DirAccess.get_files_at(other_dir):
		DirAccess.remove_absolute(other_dir.path_join(f))
	other.load_or_create(other_dir)
	assert_ne(await _connect_with(other.certificate), MultiplayerPeer.CONNECTION_CONNECTED,
			"A server that can't prove it holds the pinned certificate's key is refused")
	for e in get_errors():  # mbedtls reports the failed check.
		if not e.handled and ("TLS" in str(e.code, e.rationale) or "x509" in str(e.code, e.rationale).to_lower()):
			e.handled = true


## Connects a client that trusts [param pin] to a server using [member identity];
## returns the client's status once it settles.
func _connect_with(pin: X509Certificate) -> int:
	var server := ENetMultiplayerPeer.new()
	server.create_server(PORT, 2)
	Network.secure_server(server, identity)
	var client := ENetMultiplayerPeer.new()
	client.create_client("127.0.0.1", PORT)
	Network.secure_client(client, "127.0.0.1", pin)
	await Ticks.until_real(func() -> bool:
		server.poll()
		client.poll()
		return client.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTING, 5.0)
	var status := client.get_connection_status()
	client.close()
	server.close()
	return status


func test_a_forgotten_server_is_new_again_and_others_stay() -> void:
	var known := KnownServers.new(PATH)
	known.remember("10.0.0.1", 2258, _pem())
	known.remember("10.0.0.2", 2258, _pem())
	known.forget("10.0.0.1", 2258)
	known.forget("10.0.0.3", 2258)  # Never joined: nothing to do.
	assert_null(KnownServers.new(PATH).pinned("10.0.0.1", 2258))
	assert_not_null(KnownServers.new(PATH).pinned("10.0.0.2", 2258))


func test_a_server_whose_certificate_changed_still_answers() -> void:
	var server := ENetMultiplayerPeer.new()
	server.create_server(PORT, 2)
	Network.secure_server(server, identity)
	var poll := func() -> void: server.poll()
	get_tree().process_frame.connect(poll)
	assert_true(await Network.answers("127.0.0.1", PORT))
	assert_true(await Network.answers("127.0.0.1", PORT, identity.certificate),
			"a join that failed for another reason is not a changed certificate")
	get_tree().process_frame.disconnect(poll)
	server.close()


func test_no_server_does_not_answer() -> void:
	assert_false(await Network.answers("127.0.0.1", PORT, null, 0.3))
	for e in get_errors():  # mbedtls reports the packets nobody takes.
		if not e.handled and ("TLS" in str(e.code, e.rationale) or "0x" in str(e.code, e.rationale)
				or "Sending failed" in str(e.code, e.rationale)):
			e.handled = true


func test_a_changed_certificate_is_put_to_the_player() -> void:
	var text := Network.certificate_changed_text("10.0.0.1:2258")
	assert_string_contains(text, "10.0.0.1:2258")
	assert_string_contains(text, "password", "says what they risk")


func test_the_player_is_asked_then_trusts_the_new_certificate_and_joins() -> void:
	var other := ServerIdentity.new()
	DirAccess.make_dir_recursive_absolute(DIR + "_other")
	other.load_or_create(DIR + "_other")
	KnownServers.new(PATH).remember("127.0.0.1", PORT, other.certificate.save_to_string())
	var server := ENetMultiplayerPeer.new()
	server.create_server(PORT, 4)
	Network.secure_server(server, identity)
	var poll := func() -> void: server.poll()
	get_tree().process_frame.connect(poll)
	var network: Node = Network.new()
	network.known_servers_path = PATH
	add_child_autofree(network)
	var client := SceneMultiplayer.new()
	client.multiplayer_peer = OfflineMultiplayerPeer.new()
	get_tree().set_multiplayer(client, network.get_path())
	watch_signals(network)
	network.join_game("127.0.0.1", PORT, "Ivanova", "", "secret")
	await Ticks.until_real(func() -> bool: return get_signal_emit_count(network, "certificate_changed") > 0 \
			or get_signal_emit_count(network, "auth_failed") > 0, 10.0)
	assert_signal_emitted_with_parameters(network, "certificate_changed", ["127.0.0.1:%d" % PORT])
	assert_signal_not_emitted(network, "auth_failed")
	assert_not_null(KnownServers.new(PATH).pinned("127.0.0.1", PORT), "kept until they say so")
	network.trust_and_join_again()
	assert_null(KnownServers.new(PATH).pinned("127.0.0.1", PORT))
	assert_eq(network.player_password, "secret", "with the login they typed")
	await Ticks.until_real(func() -> bool:
		return network.peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTING, 5.0)
	assert_eq(network.peer.get_connection_status(), MultiplayerPeer.CONNECTION_CONNECTED, "let in")
	network._go_offline()
	get_tree().set_multiplayer(null, network.get_path())
	get_tree().process_frame.disconnect(poll)
	server.close()
	for e in get_errors():  # mbedtls reports the refused check, on both sides; the log says why it failed.
		if not e.handled and ("TLS" in str(e.code, e.rationale) or "x509" in str(e.code, e.rationale).to_lower()
				or "another certificate" in str(e.code, e.rationale)):
			e.handled = true
