extends GutTest
## WorldReplicator: what a joining client is told about the world, besides the
## ships and crews its spawners bring (those go by interest, network/). A
## snapshot on join, replacing the client's copy as a whole; never patched from
## client data. Offline, this machine is the server: its world is always ready.

var galaxy: Galaxy
var _peer: ENetMultiplayerPeer


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func after_each() -> void:
	if _peer:
		_peer.close()
		get_tree().set_multiplayer(null, galaxy.get_path())
		_peer = null


func _make_client() -> void:
	var client := SceneMultiplayer.new()
	_peer = ENetMultiplayerPeer.new()
	_peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = _peer
	get_tree().set_multiplayer(client, galaxy.get_path())


func test_the_server_world_is_ready_at_once() -> void:
	assert_true(galaxy.replicator.world_ready())


func test_a_client_waits_for_the_snapshot() -> void:
	_make_client()
	assert_false(galaxy.replicator.world_ready())


func test_a_snapshot_replaces_the_clients_factions() -> void:
	var server_factions := FactionRegistry.new()
	server_factions.create("Earth Alliance", false, true)
	server_factions.create("Narn Regime")
	var snapshot := WorldReplicator.snapshot_of(server_factions)
	_make_client()
	galaxy.factions.create("Stale")
	watch_signals(galaxy.replicator)
	galaxy.replicator.apply_snapshot(snapshot)
	assert_signal_emitted(galaxy.replicator, "snapshot_received")
	assert_true(galaxy.replicator.world_ready())
	assert_eq(galaxy.factions.size(), 2)
	assert_null(galaxy.factions.find_by_name("Stale"))
	assert_not_null(galaxy.factions.find_by_name("Earth Alliance"))


func test_a_snapshot_from_another_version_is_refused() -> void:
	# A server and client from different builds must not half-apply a world.
	_make_client()
	var snapshot := WorldReplicator.snapshot_of(FactionRegistry.new())
	snapshot["version"] = WorldReplicator.SNAPSHOT_VERSION + 1
	galaxy.factions.create("Mine")
	galaxy.replicator.apply_snapshot(snapshot)
	assert_false(galaxy.replicator.world_ready())
	assert_not_null(galaxy.factions.find_by_name("Mine"), "left as it was")


func test_a_systems_play_testing_rules_reach_clients() -> void:
	# HUD colours read System.arena, but a client's systems are plain scenes
	# from the spawner: the scenario's rules come in the snapshot.
	var server_system: System = Content.instantiate(&"b5:ran")
	server_system.name = "ran"
	server_system.arena = true
	galaxy.zones.add_system(server_system)
	var snapshot := WorldReplicator.snapshot_of(FactionRegistry.new(), galaxy.zones)
	server_system.arena = false  # As a client's spawned copy is.
	_make_client()
	galaxy.replicator.apply_snapshot(snapshot)
	assert_true(server_system.arena, "a system already there")
	assert_false(server_system.players_use_any_console)
	var later: System = autofree(Content.instantiate(&"b5:ran"))
	later.name = "ran"
	galaxy.zones.zone_added.emit(later)  # As the spawner's arrives (Zones._on_child_entered).
	assert_true(later.arena, "and one that arrives after")
