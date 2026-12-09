extends GutTest
## Leaving a game for the main menu (owner, 2026-12-08: a proper leave path):
## a listen host's Menu on the end screen, or a client whose server went. The
## world is taken down here (offline by then: nothing is sent), nothing is
## rebuilt, and the machine can host or join again in the same run.

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _build_pve() -> void:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))


func test_leaving_takes_the_world_down_without_a_new_one() -> void:
	_build_pve()
	galaxy.get_node("Players").register_player("Host", "", 1)
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	watch_signals(galaxy)
	galaxy.leave_world()
	await wait_process_frames(1)
	assert_false(is_instance_valid(ran), "its systems go")
	assert_eq(galaxy.zones.systems().size(), 0, "no new world")
	assert_null(galaxy.waves)
	assert_false(galaxy.active_galaxy)
	assert_false(galaxy.listen_host)
	assert_eq(galaxy.get_node("Players").get_child_count(), 0, "nobody is in a game here")
	assert_signal_emitted(galaxy, "world_left")
	assert_signal_not_emitted(galaxy, "world_built")


func test_a_game_can_be_hosted_again_after_leaving() -> void:
	_build_pve()
	galaxy.status.lose("Babylon 5")
	galaxy.leave_world()
	await wait_process_frames(1)
	assert_false(galaxy.status.over, "the end screen goes")
	assert_eq(galaxy.state.players.log_in("Host", ""), 1, "a new game's logins start afresh")
	galaxy.scenario_id = &"b5:pvp"
	assert_true(galaxy.start_new_world(true), "a new game")
	assert_not_null(galaxy.zones.system_for_content(&"b5:ran"))
	assert_null(galaxy.waves, "PvP has none")


func test_a_client_forgets_who_it_was() -> void:
	LocalGameManager.player_id = 3
	galaxy.replicator.apply_snapshot(WorldReplicator.snapshot_of(FactionRegistry.new()))
	galaxy.leave_world()
	assert_eq(LocalGameManager.player_id, -1)
	assert_false(galaxy.replicator.has_snapshot(), "waits for the next server's world")


func test_the_spawn_picker_goes_with_the_world() -> void:
	var flow := JoinFlow.new(galaxy)
	add_child_autofree(flow)
	galaxy.ready_to_spawn.emit()
	galaxy.leave_world()
	assert_false(flow.menu.visible)
	galaxy.replicator.apply_snapshot(WorldReplicator.snapshot_of(FactionRegistry.new()))
	assert_false(flow.menu.visible, "not wanted any more: shown again only on joining")


func test_leaving_while_a_world_loads_stops_its_build() -> void:
	var pending := []
	galaxy.scene_loader = func(paths: PackedStringArray, done: Callable) -> void:
			pending.append(func() -> void: WorldBuilder.load_now(paths, done))
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))
	watch_signals(galaxy)
	galaxy.leave_world()
	pending[0].call()  # The scenes come in after the leave.
	assert_eq(galaxy.zones.systems().size(), 0, "no half-built world")
	assert_null(galaxy.waves)
	assert_signal_not_emitted(galaxy, "world_built")
	assert_signal_not_emitted(galaxy, "ready_to_spawn", "no spawn picker over the menu")
	galaxy.scene_loader = WorldBuilder.load_now
	assert_true(galaxy.start_new_world(true), "free to build another")


func test_leaving_during_a_restart_stops_it() -> void:
	_build_pve()
	assert_true(galaxy.restart_world())
	galaxy.leave_world()  # Within end_world's frames.
	galaxy.scenario_id = &"b5:pvp"
	assert_true(galaxy.start_new_world(true), "a new game at once")
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	await wait_process_frames(Galaxy.END_WORLD_FRAMES + 2)
	assert_true(is_instance_valid(ran) and ran.is_inside_tree(), "the old restart doesn't take the new world down")
	assert_null(galaxy.waves, "nor build PvE again")
