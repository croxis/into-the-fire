extends GutTest
## PvE game over (owner, 2026-12-07): Babylon 5 is not destroyed at hull 0; its
## loss ends the game, an end screen on every machine ("Babylon 5 lost, wave N
## reached"). Wave state reaches clients for the HUD's countdown (WorldStatus).

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _build_pve() -> Ship:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world())
	for o in galaxy.zones.system_for_content(&"b5:ran").get_objects():
		if o.name == "Babylon 5":
			return o as Ship
	fail_test("no Babylon 5")
	return null


func test_an_object_that_survives_zero_hull_is_kept_at_zero() -> void:
	var object := SpaceObject.new()
	object.survives_zero_hull = true
	add_child_autofree(object)
	watch_signals(object)
	object.health = -50
	assert_false(object.is_queued_for_deletion(), "not destroyed")
	assert_eq(object.health, 0, "kept at 0")
	assert_signal_emit_count(object, "hull_lost", 1)
	assert_signal_not_emitted(object, "destroyed")
	object.health = -10
	assert_signal_emit_count(object, "hull_lost", 1, "once")


func test_an_ordinary_object_is_still_destroyed_at_zero() -> void:
	var object := SpaceObject.new()
	add_child_autofree(object)
	watch_signals(object)
	object.health = 0
	assert_signal_emitted(object, "destroyed")
	assert_signal_not_emitted(object, "hull_lost")


func test_babylon_5s_loss_ends_pve() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	assert_true(b5.survives_zero_hull, "ScenarioShip.loses_game")
	assert_false(galaxy.status.over)
	galaxy.waves.wave = 4
	galaxy.waves.server_tick(1)
	watch_signals(galaxy.status)
	b5.health = 0
	assert_true(is_instance_valid(b5) and not b5.is_queued_for_deletion(), "Babylon 5 stays")
	assert_true(galaxy.status.over)
	assert_signal_emitted(galaxy.status, "ended")
	assert_eq(galaxy.status.headline(), "Babylon 5 lost")
	assert_eq(galaxy.status.detail(), "Wave 4 reached")


func test_no_waves_come_once_the_game_is_lost() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	galaxy.waves.next_wave_tick = 0
	b5.health = 0
	await Ticks.run(120, 0, 10)
	assert_eq(galaxy.waves.wave, 0)
	assert_eq(galaxy.status.next_wave_tick, -1, "no countdown")


func test_the_wave_director_publishes_its_waves() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	galaxy.waves.server_tick(1)
	assert_eq(galaxy.status.wave, 0)
	assert_eq(galaxy.status.next_wave_tick, galaxy.waves.next_wave_tick, "the first wave's countdown")
	galaxy.waves.wave = 2
	galaxy.waves.next_wave_tick = 5000
	galaxy.waves.server_tick(2)
	assert_eq([galaxy.status.wave, galaxy.status.next_wave_tick], [2, 5000])


func test_a_dedicated_server_restarts_30_seconds_after_the_loss() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	b5.health = 0
	assert_eq(galaxy.status.restart_tick, NetworkTime.tick + 30 * 60)


func test_a_listen_host_decides_itself() -> void:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))
	galaxy.status.lose("Babylon 5")
	assert_eq(galaxy.status.restart_tick, -1, "no countdown: Restart or Menu")


func test_a_client_gets_the_status_whole() -> void:
	var server := WorldStatus.new(galaxy)
	var client := WorldStatus.new(galaxy)
	autofree(server)
	autofree(client)
	server.wave = 3
	server.next_wave_tick = 900
	server.over = true
	server.lost = "Babylon 5"
	server.restart_tick = 2000
	watch_signals(client)
	client.apply(server.to_data())
	assert_eq(client.to_data(), server.to_data())
	assert_signal_emitted(client, "ended")
	assert_eq(client.headline(), "Babylon 5 lost")


func test_countdown_seconds() -> void:
	assert_eq(WorldStatus.seconds_until(600, 0), 10)
	assert_eq(WorldStatus.seconds_until(600, 599.5), 1, "rounded up")
	assert_eq(WorldStatus.seconds_until(600, 700), 0, "never below 0")


func test_the_hud_counts_down_to_the_next_wave() -> void:
	var status := WorldStatus.new(galaxy)
	autofree(status)
	assert_eq(WaveCountdownLabel.text_for(status, 0), "", "no waves")
	status.next_wave_tick = 1800
	assert_eq(WaveCountdownLabel.text_for(status, 0), "First wave in 0:30")
	status.wave = 2
	status.next_wave_tick = 600 + 45 * 60
	assert_eq(WaveCountdownLabel.text_for(status, 600), "Wave 2 - next in 0:45")
	status.over = true
	assert_eq(WaveCountdownLabel.text_for(status, 600), "", "gone once the game is over")


func test_the_end_screen_shows_the_loss_on_every_machine() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	var screen: EndScreen = galaxy.hud.get_node("EndScreen")
	assert_false(screen.visible)
	galaxy.waves.wave = 2
	galaxy.waves.server_tick(1)
	b5.health = 0
	assert_true(screen.visible)
	assert_eq(screen._headline.text, "Babylon 5 lost")
	assert_eq(screen._detail.text, "Wave 2 reached")
	assert_true(screen._countdown.visible, "a dedicated server's countdown")
	assert_false(screen._restart.visible, "nobody here to press Restart")


func test_only_a_listen_host_gets_restart_and_menu() -> void:
	var status := WorldStatus.new(galaxy)
	autofree(status)
	status.over = true
	assert_true(EndScreen.host_decides(status, true), "a listen host")
	assert_false(EndScreen.host_decides(status, false), "a client")
	status.restart_tick = 100
	assert_false(EndScreen.host_decides(status, true), "a dedicated server counts down")
	assert_eq(EndScreen.countdown_text(status, 100 - 30 * 60), "Restarting in 30 s")


func test_a_restart_builds_the_same_scenario_afresh() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	var players := galaxy.state.players
	galaxy.waves.wave = 5
	galaxy.waves.server_tick(1)
	b5.health = 0
	galaxy.state.air_groups.add(b5.ship_id, "Zeta Wing", 999)  # Gone with the old world.
	var old_ran := galaxy.zones.system_for_content(&"b5:ran")
	var ran_name := String(old_ran.name)
	assert_true(galaxy.restart_world())
	await wait_process_frames(Galaxy.END_WORLD_FRAMES + 1)
	assert_false(is_instance_valid(old_ran), "the old world is gone")
	assert_eq(galaxy.zones.systems().size(), 1, "one Ran")
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	assert_eq(String(ran.name), ran_name, "under its own name (clients find it by it)")
	var new_b5: Ship = null
	for o in ran.get_objects():
		if o.name == "Babylon 5":
			new_b5 = o
	assert_not_null(new_b5)
	if new_b5:
		assert_eq(new_b5.health, new_b5.max_health, "whole again")
	assert_false(galaxy.status.over)
	assert_eq(galaxy.status.wave, 0)
	assert_not_null(galaxy.waves, "a new wave director")
	if galaxy.waves:
		assert_eq(galaxy.waves.wave, 0)
	assert_same(galaxy.state.players, players, "logins kept: players keep their IDs")
	assert_eq(galaxy.state.air_groups.carrier_of(999), 0, "the old world's air groups go")
	assert_true(galaxy.hud.get_node("EndScreen").visible == false, "the end screen goes")


func test_a_dedicated_server_restarts_when_its_countdown_ends() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	b5.health = 0
	var old_ran := galaxy.zones.system_for_content(&"b5:ran")
	galaxy.status.server_tick(galaxy.status.restart_tick - 1)
	assert_true(is_instance_valid(old_ran) and old_ran.is_inside_tree(), "not yet")
	galaxy.status.server_tick(galaxy.status.restart_tick)
	await wait_process_frames(Galaxy.END_WORLD_FRAMES + 1)
	assert_false(is_instance_valid(old_ran), "restarted")
	assert_false(galaxy.status.over)


func test_a_restart_starts_the_world_records_afresh() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	var old_ids := galaxy.ids
	var old_board := galaxy.state.objectives
	var old_interest := galaxy.interest
	var old_economy := galaxy.state.economy
	galaxy.register_pilot(7, autofree(Character.new()))
	assert_true(galaxy.restart_world())
	assert_false(galaxy.restart_world(), "once")
	await wait_process_frames(Galaxy.END_WORLD_FRAMES + 1)
	assert_ne(galaxy.ids, old_ids, "IDs count from 1 again")
	assert_ne(galaxy.state.objectives, old_board, "no old orders")
	assert_same(galaxy.state.objectives.ids, galaxy.ids, "the board takes the new IDs")
	assert_ne(galaxy.interest, old_interest, "no client knows the old ships")
	assert_ne(galaxy.state.economy, old_economy,
			"no old treasuries: the new world's factions reuse their IDs")
	assert_eq(galaxy.inputs_from(7, PackedByteArray()), Galaxy.NO_PILOT, "the old pilots are gone")


func test_a_scenario_that_cant_be_built_is_not_taken_down() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	galaxy.scenario_id = &"b5:no_such_scenario"
	assert_false(galaxy.restart_world())
	for e in get_errors():  # The missing scenario's, expected.
		e.handled = true
	assert_true(ran.is_inside_tree(), "the world stays")


func test_a_client_told_of_a_new_world_picks_a_spawn_again() -> void:
	watch_signals(galaxy)
	galaxy._world_restarted()
	assert_signal_emitted(galaxy, "ready_to_spawn", "the join menu shows again")


func test_the_game_over_command_loses_the_game_by_damage() -> void:
	var b5 := _build_pve()
	if b5 == null:
		return
	assert_true(WorldCommands.new(galaxy).game_over())
	assert_eq(b5.health, 0)
	assert_true(galaxy.status.over)
	assert_eq(galaxy.status.headline(), "Babylon 5 lost")


func test_the_game_over_command_needs_something_to_lose() -> void:
	galaxy.scenario_id = &"b5:pvp"
	assert_true(galaxy.start_new_world())
	assert_false(WorldCommands.new(galaxy).game_over(), "PvP has nothing whose loss ends it")
	assert_false(galaxy.status.over)


func test_a_listen_hosts_end_screen_has_its_buttons() -> void:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))
	galaxy.status.lose("Babylon 5")
	var screen: EndScreen = galaxy.hud.get_node("EndScreen")
	assert_true(screen.is_visible_in_tree(), "on screen")
	assert_true(screen._restart.is_visible_in_tree(), "Restart")
	assert_true(screen._menu.is_visible_in_tree(), "Menu")
	assert_false(screen._countdown.visible, "no countdown: the host decides")


func test_the_end_screen_is_in_the_middle_of_the_window_over_the_hud() -> void:
	# Playtest 2026-12-08: it sat off the top-left corner, under the Launch HUD.
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))
	galaxy.status.lose("Babylon 5")
	var screen: EndScreen = galaxy.hud.get_node("EndScreen")
	galaxy.hud.add_child(Control.new())  # A HUD shown after it (the passenger HUD).
	await wait_process_frames(2)  # Containers lay out deferred.
	var window := screen.get_viewport_rect()
	var panel := screen._panel.get_global_rect()
	assert_true(window.encloses(panel), "all of it on screen: %s in %s" % [panel, window])
	assert_almost_eq(panel.get_center(), window.get_center(), Vector2.ONE * 2.0, "centred")
	assert_gt(screen.z_index, 0, "over HUDs shown after it")


func test_pressing_restart_restarts_the_world() -> void:
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world(true))
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	galaxy.status.lose("Babylon 5")
	var screen: EndScreen = galaxy.hud.get_node("EndScreen")
	screen._restart.pressed.emit()
	await wait_process_frames(Galaxy.END_WORLD_FRAMES + 2)
	assert_false(is_instance_valid(ran), "the old world went")
	assert_not_null(galaxy.zones.system_for_content(&"b5:ran"), "a new one")
	assert_false(screen.visible, "the end screen went")
