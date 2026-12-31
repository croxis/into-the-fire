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
## How many real days of money history the save keeps (--ledger-days): older
## transfers become one summary per account (EconomySave.archive). 0: all of it.
var ledger_days := 0
## What the world's object tables hold, so a save writes only what changed
## (#39). Set by WorldBuilder for each world it builds.
var objects := ObjectSave.new()
## Where the world's player characters are, written between saves on
## important events (note, #41). Set by WorldBuilder for each world it builds.
var journal := PlayerJournal.new()

var _galaxy: Galaxy
## The economy whose history the last autosave queued, and how far
## (Economy.history_marks): it forgets that once the write is known to be done.
var _queued_economy: Economy
var _queued_marks := {}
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
	var last := _settle_queued()
	if last != OK:
		Log.log(["The last autosave failed: ", error_string(last)], Log.MessageType.ERROR)
	WorldSave.queue_save(_galaxy, store, NetworkTime.tick, objects, journal)
	_queued_economy = _galaxy.state.economy
	_queued_marks = _queued_economy.history_marks()
	if ledger_days > 0:
		# Apart from the save: if it fails, the save stands and the next one tries again.
		store.queue_transaction(EconomySave.archive(_queued_economy, _archive_before()), _log_archived)
	Log.log(["Autosaving ", _galaxy.game_name, " at tick ", NetworkTime.tick], Log.MessageType.INFO)


## Saves the world now and waits for the write (a clean shutdown). Returns
## OK, or why not; does nothing (OK) with no store or no world.
func save_now() -> Error:
	if store == null or not _can_save():
		return OK
	var queued := _settle_queued()
	var err := WorldSave.save(_galaxy, store, NetworkTime.tick, objects, journal)
	if err == OK:
		_galaxy.state.economy.forget_saved(store, _galaxy.state.economy.history_marks())
		if ledger_days > 0:
			_log_archived(store.transaction(EconomySave.archive(_galaxy.state.economy, _archive_before())))
		Log.log(["Saved ", _galaxy.game_name, " at tick ", NetworkTime.tick, ": ", objects.size(), " objects"],
				Log.MessageType.INFO)
	else:
		Log.log(["Saving ", _galaxy.game_name, " failed: ", error_string(err)], Log.MessageType.ERROR)
		objects.forget()
	return err if err != OK else queued


## The real time (Unix seconds) history is archived up to.
func _archive_before() -> int:
	return int(Time.get_unix_time_from_system()) - ledger_days * 86_400


static func _log_archived(err: Error) -> void:
	if err != OK:
		Log.log(["Archiving old transfers failed (", error_string(err), "); they stay in the save"],
				Log.MessageType.ERROR)


## Waits for what was queued and returns how it went. Written: the economy
## forgets the history it held for it. Failed: the next save writes that again,
## and every object.
func _settle_queued() -> Error:
	var err := store.flush()
	if err != OK:
		objects.forget()
	elif _queued_economy:
		_queued_economy.forget_saved(store, _queued_marks)
	_queued_economy = null
	return err


## Journals [param character] (players only) after [param event] (spawn,
## launch, dock, jump): its row is written now, in a small transaction of its
## own on the writer thread, after any save queued before it. With it goes their
## login, which the last save lacks if they joined after it; on every event, not
## only the first, so one failed write loses nothing. Never their money: that is
## only in saves (EconomySave). [param home] and [param left_ship_id]: see
## PlayerJournal.entry_of.
func note(character: Character, event: StringName, home: Ship = null, left_ship_id := 0) -> void:
	if character == null or not character.is_player() or store == null or not _can_save():
		return
	# The tables with it: a new world's first event may come before its first save.
	var statements := [[PlayerJournal.TABLE], PlayerJournal.upsert(
			journal.entry_of(character, event, NetworkTime.tick, home, left_ship_id))]
	var login := _galaxy.state.players.login_of(character.get_player_id())
	if not login.is_empty():
		statements.append_array([[WorldSave.PLAYERS_TABLE], WorldSave.upsert_player(login)])
	store.queue_transaction(statements)


## Writes [param character]'s merit and earned ranks at once (docked, promoted or shot down),
## and the rank in their journal row: in one transaction, or a crash between them could leave a
## rank without its merit. The rest of the row is left alone, as it says what their dock left behind.
func note_merit(character: Character) -> void:
	if character == null or not character.is_player() or store == null or not _can_save():
		return
	var id := character.get_player_id()
	var state := _galaxy.state
	var statements := [[PlayerJournal.TABLE], [WorldSave.PLAYER_RANKS_TABLE], [WorldSave.PLAYER_MERIT_TABLE],
			["DELETE FROM player_ranks WHERE player_id = ?", [id]]]  # One lost has no row to write over.
	statements.append_array(WorldSave.upsert_ranks(id, state.promotions.get(id, {})))
	statements.append_array(WorldSave.upsert_merit(id, state.merit.get(id, {})))
	statements.append(["UPDATE player_characters SET rank = ? WHERE player_id = ?", [character.rank, id]])
	store.queue_transaction(statements)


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
