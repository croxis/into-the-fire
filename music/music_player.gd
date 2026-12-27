class_name MusicPlayer
extends Node
## Loops the soundtrack on this machine: each track once, in TRACKS order, then
## from the first again. Client-side only; entry.gd adds it where someone plays
## on a screen, and not with test flags (LaunchOptions.wants_music).
##
## Hyperspace (owner, 2026-12-22): when the local player's ship rides into a vortex
## from a system, the soundtrack fades out and pauses; in hyperspace a seamless loop
## plays; riding a vortex back out, the loop stops and the soundtrack fades back in
## where it left off. It watches the player's ship a few times a second (mode_for)
## instead of listening for events, because a zone transfer gives the ship a new
## character and nodes.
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
## Plays on a loop while the player is in hyperspace (its import loops forward).
const HYPERSPACE_LOOP := &"b5:hyperspace_loop"
## How often it checks where the player's ship is, in seconds. Finding the
## player's character walks the world's tree, so not every frame.
const CHECK_INTERVAL := 0.25
## How long the player may be without a ship before the soundtrack comes back,
## in seconds: longer than a zone transfer's gap, so a ship destroyed in a vortex
## or in hyperspace doesn't leave silence or the loop over the respawn screen.
const SHIPLESS_SECONDS := 3.0
## Volume of a faded-out player, in dB.
const SILENT_DB := -60.0

enum Mode {
	SOUNDTRACK,  ## In a system, or riding out of hyperspace.
	QUIET,  ## Riding into hyperspace: soundtrack fading out, no loop yet.
	HYPERSPACE,  ## In hyperspace: the loop.
}

## The world whose local player it follows; null plays the soundtrack only.
var galaxy: Galaxy
## How long a fade takes, in seconds. 0 switches at once (tests).
var fade_seconds := 2.0

var _player: AudioStreamPlayer
var _hyperspace: AudioStreamPlayer
## Index into TRACKS of the track that is playing, or -1 before the first.
var _index := -1
var _mode := Mode.SOUNDTRACK
var _since_check := 0.0
var _shipless_for := 0.0
var _soundtrack_fade: Tween
var _hyperspace_fade: Tween


## Which music fits a ship that is [param in_hyperspace] or not, and is
## [param riding_in] to a vortex (its EntryRide) or not.
static func mode_for(in_hyperspace: bool, riding_in: bool) -> Mode:
	if in_hyperspace:
		return Mode.SOUNDTRACK if riding_in else Mode.HYPERSPACE
	return Mode.QUIET if riding_in else Mode.SOUNDTRACK


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "Track"
	add_child(_player)
	_player.finished.connect(_on_track_finished)
	_hyperspace = AudioStreamPlayer.new()
	_hyperspace.name = "Hyperspace"
	_hyperspace.stream = ResourceLoader.load(Content.path_of(HYPERSPACE_LOOP)) as AudioStream
	add_child(_hyperspace)


func _process(delta: float) -> void:
	_since_check += delta
	if galaxy == null or _since_check < CHECK_INTERVAL:
		return
	var me := galaxy.zones.player_character(LocalGameManager.player_id)
	var ship := me.current_ship if me else null
	if ship:
		observe(true, System.find_for(ship) == galaxy.zones.hyperspace(), ship.rides.entry != null, _since_check)
	else:
		observe(false, false, false, _since_check)
	_since_check = 0.0


## Follows what the local player's ship does, [param seconds] after the last look:
## whether there is one ([param has_ship]), is [param in_hyperspace] and is
## [param riding_in] to a vortex. A short gap without a ship (a zone transfer)
## keeps what plays.
func observe(has_ship: bool, in_hyperspace: bool, riding_in: bool, seconds: float) -> void:
	if has_ship:
		_shipless_for = 0.0
		set_mode(mode_for(in_hyperspace, riding_in))
		return
	_shipless_for += seconds
	if _shipless_for >= SHIPLESS_SECONDS:
		set_mode(Mode.SOUNDTRACK)


## Starts the loop from its first track. Does nothing when it is already playing.
func start() -> void:
	if _player.playing or _player.stream_paused:  # Paused for hyperspace: not "playing".
		return
	_play_from(0)


## The ID of the track now playing, or &"" when stopped.
func current_track() -> StringName:
	if _index < 0 or not _player.playing:
		return &""
	return TRACKS[_index]


## Whether the soundtrack is paused for hyperspace (once its fade-out is done).
func soundtrack_paused() -> bool:
	return _player.stream_paused


## Whether the hyperspace loop is playing.
func hyperspace_playing() -> bool:
	return _hyperspace.playing


## Fades the music over to [param mode].
func set_mode(mode: Mode) -> void:
	if mode == _mode:
		return
	_mode = mode
	match mode:
		Mode.SOUNDTRACK:
			_fade_out(_hyperspace, false)
			_fade_in(_player)
		Mode.QUIET:
			_fade_out(_player, true)
		Mode.HYPERSPACE:
			_fade_out(_player, true)
			_fade_in(_hyperspace)


## Back to the soundtrack at once (this machine left its world).
func reset() -> void:
	var fade := fade_seconds
	fade_seconds = 0.0
	set_mode(Mode.SOUNDTRACK)
	fade_seconds = fade


## Plays the track at [param index] (wrapping around), or the next one that
## loads when a file is missing, so one bad file does not stop the loop.
func _play_from(index: int) -> void:
	for attempt in TRACKS.size():
		_index = (index + attempt) % TRACKS.size()
		var stream := ResourceLoader.load(Content.path_of(TRACKS[_index])) as AudioStream
		if stream:
			_player.stream = stream
			_player.play()
			_player.stream_paused = _mode != Mode.SOUNDTRACK
			return
		push_error("Music: cannot load %s" % TRACKS[_index])
	_index = -1


func _on_track_finished() -> void:
	_play_from(_index + 1)


## Fades [param who] up to full volume, unpausing the soundtrack or starting the loop.
func _fade_in(who: AudioStreamPlayer) -> void:
	if who == _player:
		_player.stream_paused = false
	elif not who.playing and who.stream:
		who.volume_db = SILENT_DB
		who.play()
	_fade(who, 0.0, func() -> void: pass)


## Fades [param who] out, then pauses it ([param pause]) or stops it.
func _fade_out(who: AudioStreamPlayer, pause: bool) -> void:
	var done := func() -> void:
		if pause:
			who.stream_paused = true
		else:
			who.stop()
	_fade(who, SILENT_DB, done)


func _fade(who: AudioStreamPlayer, to_db: float, done: Callable) -> void:
	var old := _soundtrack_fade if who == _player else _hyperspace_fade
	if old and old.is_valid():
		old.kill()
	if fade_seconds <= 0.0 or not is_inside_tree():
		who.volume_db = to_db
		done.call()
		return
	var tween := create_tween()
	tween.tween_property(who, "volume_db", to_db, fade_seconds)
	tween.tween_callback(done)
	if who == _player:
		_soundtrack_fade = tween
	else:
		_hyperspace_fade = tween
