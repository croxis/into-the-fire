extends GutTest
## The soundtrack: Combat Sim's main theme, then the five battle themes, looping.

var player: MusicPlayer


func before_each() -> void:
	player = MusicPlayer.new()
	add_child_autofree(player)


func test_playlist_starts_with_main_theme_then_battle_themes() -> void:
	assert_eq(MusicPlayer.TRACKS, [
		&"b5:combat_sim_main_theme",
		&"b5:battle_themes_1",
		&"b5:battle_themes_2",
		&"b5:battle_themes_3",
		&"b5:battle_themes_4",
		&"b5:battle_themes_5",
	] as Array[StringName])


func test_every_track_is_a_registered_audio_file() -> void:
	for id in MusicPlayer.TRACKS:
		assert_true(Content.has(id), "%s is in the manifest" % id)
		assert_not_null(ResourceLoader.load(Content.path_of(id)) as AudioStream, "%s loads" % id)


func test_plays_in_order_and_loops() -> void:
	player.start()
	assert_eq(player.current_track(), MusicPlayer.TRACKS[0])
	for i in range(1, MusicPlayer.TRACKS.size()):
		player._on_track_finished()
		assert_eq(player.current_track(), MusicPlayer.TRACKS[i])
	player._on_track_finished()
	assert_eq(player.current_track(), MusicPlayer.TRACKS[0], "back to the main theme")


func test_start_twice_keeps_the_current_track() -> void:
	player.start()
	player._on_track_finished()
	player.start()
	assert_eq(player.current_track(), MusicPlayer.TRACKS[1])


# Hyperspace (owner, 2026-12-22): the soundtrack fades out and pauses as the ship
# rides into a vortex; a loop plays in hyperspace; the soundtrack comes back on the
# ride out.

func test_hyperspace_loop_is_a_registered_looping_sound() -> void:
	assert_true(Content.has(MusicPlayer.HYPERSPACE_LOOP))
	var stream := ResourceLoader.load(Content.path_of(MusicPlayer.HYPERSPACE_LOOP)) as AudioStreamWAV
	assert_not_null(stream, "loads as a WAV")
	assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, "loops seamlessly")


func test_mode_follows_where_the_ship_is_and_whether_it_rides_in() -> void:
	assert_eq(MusicPlayer.mode_for(false, false), MusicPlayer.Mode.SOUNDTRACK, "in a system")
	assert_eq(MusicPlayer.mode_for(false, true), MusicPlayer.Mode.QUIET, "riding into hyperspace")
	assert_eq(MusicPlayer.mode_for(true, false), MusicPlayer.Mode.HYPERSPACE, "in hyperspace")
	assert_eq(MusicPlayer.mode_for(true, true), MusicPlayer.Mode.SOUNDTRACK, "riding out of hyperspace")


func test_riding_in_pauses_the_soundtrack_then_hyperspace_loops() -> void:
	player.fade_seconds = 0.0
	player.start()
	player._on_track_finished()
	player.set_mode(MusicPlayer.Mode.QUIET)
	assert_true(player.soundtrack_paused(), "soundtrack paused on the way in")
	assert_false(player.hyperspace_playing())
	player.set_mode(MusicPlayer.Mode.HYPERSPACE)
	assert_true(player.hyperspace_playing(), "loop plays in hyperspace")
	assert_true(player.soundtrack_paused())


func test_riding_out_resumes_the_same_track() -> void:
	player.fade_seconds = 0.0
	player.start()
	player._on_track_finished()
	player.set_mode(MusicPlayer.Mode.QUIET)
	player.set_mode(MusicPlayer.Mode.HYPERSPACE)
	player.set_mode(MusicPlayer.Mode.SOUNDTRACK)
	assert_false(player.soundtrack_paused(), "soundtrack back")
	assert_false(player.hyperspace_playing(), "loop stopped")
	assert_eq(player.current_track(), MusicPlayer.TRACKS[1], "where it left off")


func test_leaving_the_world_brings_the_soundtrack_back() -> void:
	player.fade_seconds = 0.0
	player.start()
	player.set_mode(MusicPlayer.Mode.HYPERSPACE)
	player.reset()
	assert_false(player.soundtrack_paused())
	assert_false(player.hyperspace_playing())


func test_start_while_paused_for_hyperspace_keeps_the_track() -> void:
	player.fade_seconds = 0.0
	player.start()
	player._on_track_finished()
	player.set_mode(MusicPlayer.Mode.HYPERSPACE)
	player.start()  # A world restart signals ready_to_spawn again.
	player.set_mode(MusicPlayer.Mode.SOUNDTRACK)
	assert_eq(player.current_track(), MusicPlayer.TRACKS[1])


func test_a_short_gap_without_a_ship_keeps_the_loop() -> void:
	player.fade_seconds = 0.0
	player.start()
	player.observe(true, true, false, 0.25)
	player.observe(false, false, false, 1.0)  # Zone transfer: a new ship spawns.
	assert_true(player.hyperspace_playing())


func test_losing_the_ship_brings_the_soundtrack_back() -> void:
	player.fade_seconds = 0.0
	player.start()
	player.observe(true, true, false, 0.25)
	player.observe(false, false, false, MusicPlayer.SHIPLESS_SECONDS + 0.1)
	assert_false(player.hyperspace_playing(), "destroyed in hyperspace")
	assert_false(player.soundtrack_paused())
