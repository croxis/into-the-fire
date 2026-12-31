class_name WorldList
extends RefCounted
## The saved worlds in a folder (saves slice 8, #43), for the main menu's Load
## Game page: which there are, what each holds, why one can't be loaded, names
## for new ones, and deleting one. World NAME is NAME.sqlite there, as
## --world=NAME finds it.
##
## Listing never changes a world. Opening its database would (it switches the
## file to WAL mode, makes the -wal and -shm files, and folds a crashed
## server's -wal into it), and the binding's read-only mode can't read a WAL
## database at all. So each is read from a copy of its files, removed again.
## One in use (SaveLock) is read in place: it is open already, so a second
## connection changes nothing, while a copy could catch it between two writes
## and, in the process that plays it, would drop SQLite's own locks on it.

const EXTENSION := ".sqlite"
## SQLite's write-ahead log, beside a database that is open or wasn't closed.
const LOG_SUFFIX := "-wal"
const MAX_NAME := 64
## How every SQLite database file begins.
const HEADER := "SQLite format 3"


## A world in the folder.
class Entry:
	extends RefCounted
	## Its name: the file's, without .sqlite.
	var world := ""
	var path := ""
	## What players see; empty when it can't be read.
	var game_name := ""
	var scenario_id: StringName
	## Its scenario's title, or its ID when no mod here has it.
	var game_type := ""
	## When it was last saved, in Unix seconds (the file's own time when it can't be read).
	var last_played := 0
	## Why it can't be continued, for the player; empty when it can.
	var problem := ""
	## A server or game, this one too, is playing it now.
	var in_use := false
	## Its log is still there: it is in use, or what ran it crashed.
	var unclean := false


## The worlds in folder [param dir], last played first. No folder: none.
static func in_dir(dir: String) -> Array[Entry]:
	var out: Array[Entry] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(EXTENSION):
			out.append(read(dir.path_join(file)))
	out.sort_custom(func(a: Entry, b: Entry) -> bool:
			return a.last_played > b.last_played or (a.last_played == b.last_played and a.world < b.world))
	return out


## What the save at [param path] holds.
static func read(path: String) -> Entry:
	var entry := Entry.new()
	entry.path = path
	entry.world = path.get_file().trim_suffix(EXTENSION)
	entry.unclean = FileAccess.file_exists(path + LOG_SUFFIX)
	entry.last_played = FileAccess.get_modified_time(path)
	if not valid_name(entry.world):
		entry.problem = "Rename its file: only letters, digits, _ and - can be loaded"
		return entry
	entry.in_use = SaveLock.is_held(path)
	if entry.in_use:
		if entry.unclean:  # Else it is only being made now.
			_read_save(path, entry)
		entry.problem = "In use: a server or game on this machine is running it. Stop that first."
		return entry
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		entry.problem = "Its file can't be read"
		return entry
	# Checked before SQLite sees it: anything else is an engine error there.
	if file.get_length() > 0 and file.get_buffer(HEADER.length()).get_string_from_ascii() != HEADER:
		entry.problem = "Damaged: not a saved world"
		return entry
	file.close()
	var copy_dir := "user://world_list_%d" % OS.get_process_id()
	var copy := copy_dir.path_join("copy" + EXTENSION)
	DirAccess.make_dir_absolute(copy_dir)
	var err := DirAccess.copy_absolute(path, copy)
	if err == OK and entry.unclean:
		err = DirAccess.copy_absolute(path + LOG_SUFFIX, copy + LOG_SUFFIX)
	if err == OK:
		_read_save(copy, entry)
	else:
		entry.problem = "Its file can't be read"
	for suffix in ["", LOG_SUFFIX, "-shm"]:  # It holds logins: never left behind.
		if FileAccess.file_exists(copy + suffix):
			DirAccess.remove_absolute(copy + suffix)
	DirAccess.remove_absolute(copy_dir)
	return entry


static func _read_save(path: String, entry: Entry) -> void:
	var store := SqliteSaveStore.new()
	if store.open(path) != OK:
		entry.problem = "Damaged: it can't be opened"
		return
	var meta := WorldSave.meta(store)
	if not meta.is_empty():
		entry.game_name = String(meta.game_name)
		entry.scenario_id = StringName(meta.scenario_id)
		entry.game_type = scenario_title(entry.scenario_id)
		entry.last_played = int(meta.saved_unix)
	var refusal := WorldSave.refusal(store.get_version())
	if refusal:
		entry.problem = refusal
	elif meta.is_empty():
		entry.problem = "Damaged: its world is missing" if store.get_version() > 0 \
				else "Empty: it stopped before its first save"
	else:
		entry.problem = scenario_problem(entry.scenario_id)
	store.close()


## Why a world of scenario [param id] can't be continued here, or "".
static func scenario_problem(id: StringName) -> String:
	if not Content.registry.has(id):
		return "Needs the mod \"%s\", which isn't loaded (scenario %s)" % [String(id).get_slice(":", 0), id]
	if not Galaxy.scenario_saved(id):
		return "%s starts fresh every time: it can't be continued" % scenario_title(id)
	return ""


## Scenario [param id]'s title, or its ID when it has none or isn't here.
static func scenario_title(id: StringName) -> String:
	var scenario := load(Content.path_of(id)) as Scenario if Content.registry.has(id) else null
	return scenario.title if scenario and scenario.title else String(id)


## Whether [param world] may be a world's name. It becomes a file name, so
## nothing that could leave the folder: letters, digits, _ and - only.
static func valid_name(world: String) -> bool:
	return RegEx.create_from_string("^[A-Za-z0-9_-]+\\z").search(world) != null


## The world name for a game called [param game_name] ("My World" -> My_World);
## empty when nothing in it can be used.
static func name_for(game_name: String) -> String:
	var plain := RegEx.create_from_string("[^A-Za-z0-9_-]+").sub(game_name, "_", true)
	return plain.lstrip("_").left(MAX_NAME).rstrip("_")


## Why a new world can't be called [param game_name] in [param dir], or "".
static func new_name_problem(dir: String, game_name: String) -> String:
	var world := name_for(game_name)
	if world.is_empty():
		return "The game name needs at least one letter (A to Z) or digit: its save is named after it."
	if _taken(dir, world):
		return "There is already a saved world called \"%s\". Choose another name, or continue it from Load Game." % world
	return ""


## [param game_name], or it with the first number that makes it free in [param dir].
static func free_name(dir: String, game_name: String) -> String:
	var out := game_name
	var number := 2
	while _taken(dir, name_for(out)):
		out = "%s %d" % [game_name.left(MAX_NAME - 8), number]
		number += 1
	return out


## Compared without case, as Windows does. A log alone counts: SQLite would
## replay it into a new database of that name.
static func _taken(dir: String, world: String) -> bool:
	if not DirAccess.dir_exists_absolute(dir):
		return false
	for file in DirAccess.get_files_at(dir):
		if file.to_lower() in [(world + EXTENSION).to_lower(), (world + EXTENSION + LOG_SUFFIX).to_lower()]:
			return true
	return false


## Moves world [param world] in [param dir], with its log and the backups made
## before migrations, to the system's trash ([param to_trash], called with
## each OS path; owner, 2026-12-21: a mistake can be undone). Stops at the first
## that fails. The log goes first: left behind, it would be replayed into a new
## world of that name. ERR_BUSY while a process plays it, and none can start to
## until the files are gone.
static func delete(dir: String, world: String, to_trash := Callable(OS, &"move_to_trash")) -> Error:
	var save := world + EXTENSION
	if not FileAccess.file_exists(dir.path_join(save)):
		return ERR_FILE_NOT_FOUND
	var lock := SaveLock.new()
	var locked := lock.take(dir.path_join(save))
	if locked != OK:
		return locked
	var files := PackedStringArray([save])
	if FileAccess.file_exists(dir.path_join(save + LOG_SUFFIX)):
		files.insert(0, save + LOG_SUFFIX)
	for file in DirAccess.get_files_at(dir):
		if file.begins_with(save + ".format") and file.ends_with(".bak"):
			files.append(file)
	for file in files:
		var err: Error = to_trash.call(ProjectSettings.globalize_path(dir.path_join(file)))
		if err != OK:
			return err
	lock.release()  # Windows can't remove an open file.
	DirAccess.remove_absolute(dir.path_join(save + SaveLock.SUFFIX))
	if FileAccess.file_exists(dir.path_join(save + "-shm")):  # An index of the log, nothing of its own.
		DirAccess.remove_absolute(dir.path_join(save + "-shm"))
	return OK
