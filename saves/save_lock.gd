class_name SaveLock
extends RefCounted
## Keeps a save to one process: whoever plays a world holds this until it is
## closed (SaveStore.open's `alone`). An empty file beside the save, W.sqlite.lock,
## on which an exclusive SQLite transaction stays open. The lock is the
## operating system's, not the file's being there: it goes when its process
## ends, even by a crash or SIGKILL, so a lock file left behind means nothing.
##
## Not SQLite's locking_mode=EXCLUSIVE on the save itself, because:
## - On Linux and macOS, closing any handle on a locked file drops its process's
##   locks on it (POSIX), and the world list reads saves with FileAccess. For the
##   same reason, never open a lock file with FileAccess: only SQLite, which keeps
##   count of its own handles, may.
## - Asking whether it is held would open the save, which changes its files.
## - --dump-save and the list could not read a world while it runs.
##
## Godot itself has no file locks. On Windows SQLite uses LockFileEx, which the
## OS frees the same way.

const SUFFIX := ".lock"
## How long take() waits for a held lock: is_held() holds one for an instant.
const WAIT_MS := 500

## Held while error printing is off, which is off for the whole process: two
## threads at it together could leave it off for good.
static var _quiet := Mutex.new()

## The open transaction's connection (godot-sqlite's SQLite); null: not held.
var _db: Object


## Takes the lock on the save at [param save_path]. ERR_BUSY when it is held,
## by another process or this one; ERR_CANT_OPEN when there can be no lock file
## there. Held until release() or this object is freed.
func take(save_path: String) -> Error:
	if _db:
		return ERR_ALREADY_IN_USE
	# No journal file: nothing is ever written.
	var db := _run(save_path, ["PRAGMA busy_timeout=%d" % WAIT_MS, "PRAGMA journal_mode=MEMORY", "BEGIN EXCLUSIVE"])
	if db.error_message == "":
		_db = db
		return OK
	return ERR_BUSY if _is_busy(db) else ERR_CANT_OPEN


func release() -> void:
	if _db:
		_db.close_db()
	_db = null


## Whether some process (this one too) holds the lock on the save at
## [param save_path]. Makes and changes no file.
static func is_held(save_path: String) -> bool:
	if not FileAccess.file_exists(save_path + SUFFIX):  # Looks at the folder only; doesn't open it.
		return false
	# Any read takes a shared lock, for as long as it runs: refused while an
	# exclusive one is held, but two processes asking don't refuse each other.
	var db := _run(save_path, ["SELECT count(*) FROM sqlite_master"])
	var held := _is_busy(db)
	db.close_db()
	return held


static func _is_busy(db: Object) -> bool:
	return db.error_message.contains("locked")


## Opens the lock file and runs [param statements] up to the first that fails:
## its error is in the connection's error_message (empty: all ran).
static func _run(save_path: String, statements: Array[String]) -> Object:
	var db: Object = ClassDB.instantiate(&"SQLite")
	db.path = save_path + SUFFIX
	db.default_extension = ""
	db.verbosity_level = 0
	# "Locked" is an answer here, but the binding prints every failure as an
	# error and has no way to ask it not to.
	_quiet.lock()
	var printing := Engine.print_error_messages
	Engine.print_error_messages = false
	var ok: bool = db.open_db()
	for statement in statements:
		ok = ok and db.query(statement)
	Engine.print_error_messages = printing
	_quiet.unlock()
	if ok:
		db.error_message = ""
	elif db.error_message == "":
		db.error_message = "can't open"
	return db
