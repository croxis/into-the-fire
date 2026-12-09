extends GutTest
## A machine that leaves the game it hosts can host again in the same run
## (owner, 2026-12-08: the end screen's Menu, then a new game). On its own
## multiplayer branch, so the test tree's multiplayer is left alone.

const NetworkScript := preload("res://network/network.gd")
const PORT := 2291

var net: Node
var players: Players


func before_each() -> void:
	var root := Node.new()
	add_child_autofree(root)
	get_tree().set_multiplayer(SceneMultiplayer.new(), root.get_path())
	var galaxy := preload("res://Galaxy.tscn").instantiate()
	root.add_child(galaxy)
	players = galaxy.get_node("Players")
	net = NetworkScript.new()
	net.players = players
	root.add_child(net)


func test_hosting_again_after_leaving() -> void:
	assert_true(net.host_server("Game", "Host", PORT))
	assert_true(net.multiplayer.multiplayer_peer is ENetMultiplayerPeer)
	net.leave()
	assert_true(net.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "offline")
	assert_null(net.peer)
	await wait_process_frames(1)
	assert_true(net.host_server("Game 2", "Host", PORT), "the port is free again; no signal connected twice")
	net.leave()


func test_a_host_that_left_can_join_another_game() -> void:
	# Its server handlers would otherwise answer the next server's auth as if
	# it were the server, and that login is refused as malformed.
	assert_true(net.host_server("Game", "Host", PORT))
	net.leave()
	var mp := net.multiplayer
	assert_false(mp.peer_authenticating.is_connected(net._authenticating), "no server handlers left")
	assert_false(mp.peer_authentication_failed.is_connected(net._auth_failed))
	assert_false(mp.peer_connected.is_connected(net.on_client_connected))
	assert_false(mp.peer_disconnected.is_connected(net._player_disconnected))
