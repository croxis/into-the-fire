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
