class_name WorldSaver
extends Node
## Server: saves its Galaxy's world (WorldSave) every interval_seconds while it
## runs, and once more when it shuts down (leaves the tree, as when the game
## quits). A child of Galaxy; does nothing until given a store (entry, from
## --save-dir). Autosaves copy the records on this thread and write them on
## the store's writer thread; the last save waits for its write.
##
## Counts frame time, not game time: a world paused while empty (EmptyPause
## pauses the tree, and this with it) has nothing new to save.

## Where the world is saved; null: it isn't.
var store: SaveStore
## Seconds between autosaves (--autosave); 0 for none.
var interval_seconds := 600.0
## What the world's object tables hold, so a save writes only what changed
## (#39). Set by WorldBuilder for each world it builds.
var objects := ObjectSave.new()
## Where the world's player characters are, written between saves on
## important events (note, #41). Set by WorldBuilder for each world it builds.
var journal := PlayerJournal.new()

var _galaxy: Galaxy
var _since := 0.0


func _init(galaxy: Galaxy) -> void:
	name = "WorldSaver"
	_galaxy = galaxy


func _process(delta: float) -> void:
	if store:
		advance(delta)


func _exit_tree() -> void:
	save_now()


## [param seconds] more have passed: an autosave once the interval has.
func advance(seconds: float) -> void:
	if store == null or interval_seconds <= 0.0:
		return
	_since += seconds
	if _since < interval_seconds:
		return
	_since = 0.0
	if not _can_save():
		return
	# The last autosave was written long ago: this only reports how it went.
	var last := store.flush()
	if last != OK:
		Log.log(["The last autosave failed: ", error_string(last)], Log.MessageType.ERROR)
		objects.forget()
	WorldSave.queue_save(_galaxy, store, NetworkTime.tick, objects, journal)
	Log.log(["Autosaving ", _galaxy.game_name, " at tick ", NetworkTime.tick], Log.MessageType.INFO)


## Saves the world now and waits for the write (a clean shutdown). Returns
## OK, or why not; does nothing (OK) with no store or no world.
func save_now() -> Error:
	if store == null or not _can_save():
		return OK
	var queued := store.flush()
	if queued != OK:
		objects.forget()
	var err := WorldSave.save(_galaxy, store, NetworkTime.tick, objects, journal)
	if err == OK:
		Log.log(["Saved ", _galaxy.game_name, " at tick ", NetworkTime.tick, ": ", objects.size(), " objects"],
				Log.MessageType.INFO)
	else:
		Log.log(["Saving ", _galaxy.game_name, " failed: ", error_string(err)], Log.MessageType.ERROR)
		objects.forget()
	return err if err != OK else queued


## Journals [param character] (players only) after [param event] (spawn,
## launch, dock, jump): its row is written now, in a small transaction of its
## own on the writer thread, after any save queued before it. [param home] and
## [param left_ship_id]: see PlayerJournal.entry_of.
func note(character: Character, event: StringName, home: Ship = null, left_ship_id := 0) -> void:
	if character == null or not character.is_player() or store == null or not _can_save():
		return
	# The table with it: a new world's first event may come before its first save.
	store.queue_transaction([[PlayerJournal.TABLE], PlayerJournal.upsert(
			journal.entry_of(character, event, NetworkTime.tick, home, left_ship_id))])


## Journals [param character]'s death (players only): its row goes, so its
## player picks a spawn after a restart.
func note_death(character: Character) -> void:
	if character == null or not character.is_player():
		return
	journal.forget(character.get_player_id())
	if store == null or not _can_save():
		return
	store.queue_transaction([[PlayerJournal.TABLE], PlayerJournal.delete(character.get_player_id())])


## A server with a whole world: not a client, nor a world half built or
## being taken down (which would save half of one), nor a match (PvE, PvP).
func _can_save() -> bool:
	return _galaxy.has_world() and (not multiplayer.has_multiplayer_peer() or multiplayer.is_server()) \
			and _galaxy.saves_world()
