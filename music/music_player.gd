class_name MusicPlayer
extends Node
## Loops the soundtrack on this machine: each track once, in TRACKS order, then
## from the first again. Client-side only; entry.gd adds it where someone plays
## on a screen, and not with test flags (LaunchOptions.wants_music).
##
## Tracks are content IDs (content/babylon5.cfg, [music]), so the file paths
## stay in the manifest.

## Play order: the main theme, then the battle themes, then back to the start.
const TRACKS: Array[StringName] = [
	&"b5:combat_sim_main_theme",
	&"b5:battle_themes_1",
	&"b5:battle_themes_2",
	&"b5:battle_themes_3",
	&"b5:battle_themes_4",
	&"b5:battle_themes_5",
]

var _player: AudioStreamPlayer
## Index into TRACKS of the track that is playing, or -1 before the first.
var _index := -1


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "Track"
	add_child(_player)
	_player.finished.connect(_on_track_finished)


## Starts the loop from its first track. Does nothing when it is already playing.
func start() -> void:
	if _player.playing:
		return
	_play_from(0)


## The ID of the track now playing, or &"" when stopped.
func current_track() -> StringName:
	if _index < 0 or not _player.playing:
		return &""
	return TRACKS[_index]


## Plays the track at [param index] (wrapping around), or the next one that
## loads when a file is missing, so one bad file does not stop the loop.
func _play_from(index: int) -> void:
	for attempt in TRACKS.size():
		_index = (index + attempt) % TRACKS.size()
		var stream := ResourceLoader.load(Content.path_of(TRACKS[_index])) as AudioStream
		if stream:
			_player.stream = stream
			_player.play()
			return
		push_error("Music: cannot load %s" % TRACKS[_index])
	_index = -1


func _on_track_finished() -> void:
	_play_from(_index + 1)
