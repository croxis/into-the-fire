class_name SaveStore
extends RefCounted
## Where a world's saved game lives: one database per world (design doc, Saves).
## Game code reaches the database only through this interface, so a second
## backend (PostgreSQL, later) can replace SqliteSaveStore without touching it.
##
## Portable SQL only: BIGINT (int64) and TEXT columns, `?` bindings, plain
## BEGIN/COMMIT. Floats go in DOUBLE PRECISION columns. Portable between SQLite
## and PostgreSQL (owner, 2026-12-19; MariaDB not a goal): no blobs, no JSON
## functions, no `INSERT OR REPLACE` (`INSERT ... ON CONFLICT (...) DO UPDATE`
## is the same in both). Backend-only features (SQLite's PRAGMAs) stay behind
## methods here, such as get_version.
##
## A statement is `[sql, bindings]`, for example
## `["UPDATE ship SET credits = ? WHERE id = ?", [500, 7]]`.


## Opens (creating if needed) the database at `path`, an absolute or `user://`
## path, or ":memory:" for one that lives only as long as the store (tests).
## [param _alone]: to play its world. Refused with ERR_BUSY, having touched
## nothing, while another store (in any process) has it open that way; held until
## closed, or until this process ends in any way (SQLite: SaveLock; PostgreSQL: an
## advisory lock). Without it, a store may read beside the one that plays it.
func open(_path: String, _alone := false) -> Error:
	return ERR_UNAVAILABLE


## Finishes queued work and closes the database. Safe to call twice. Call
## flush() first to learn whether queued transactions succeeded.
func close() -> void:
	pass


## Runs one statement that returns no rows.
func execute(_sql: String, _bindings: Array = []) -> Error:
	return ERR_UNAVAILABLE


## Runs one statement and returns its rows, a Dictionary per row keyed by
## column name. Empty when the query fails.
func query(_sql: String, _bindings: Array = []) -> Array[Dictionary]:
	return []


## Like query(), but returns at once: `done` is called with the rows on the main
## thread, some frames later (empty when the query fails). For reads while the
## game runs (a ledger's history), which must not wait for the disk. It sees
## every write queued before it. A failed one is not reported by flush(). A store
## that isn't open answers empty too.
func query_later(_sql: String, _bindings: Array, _done: Callable) -> void:
	pass


## Runs `statements` as one transaction: all of them are written, or (if one
## fails) none are.
func transaction(_statements: Array) -> Error:
	return ERR_UNAVAILABLE


## Like transaction(), but returns at once; the write happens in the background
## (autosave). Queued work runs in order, before anything asked for later.
## [param done], when given, is called with its Error on the main thread, some
## frames later, and flush() doesn't report it: for work that may fail without
## the saves around it having failed.
func queue_transaction(_statements: Array, _done := Callable()) -> void:
	pass


## The save format's version, 0 for a new database (SQLite: PRAGMA
## user_version). Saves and migrations read it to know what they hold.
func get_version() -> int:
	return 0


## Whether the database has [param table]: an older save may lack a newer
## component's (SQLite: sqlite_master; PostgreSQL: information_schema). A query
## on a missing table fails, which looks like no rows.
func has_table(_table: String) -> bool:
	push_error("SaveStore: has_table not implemented")  # Else saves would look empty.
	return false


## Whether [param table] has [param column] (SQLite: pragma_table_info;
## PostgreSQL: information_schema): for a format step that adds one.
func has_column(_table: String, _column: String) -> bool:
	push_error("SaveStore: has_column not implemented")
	return false


## Every table's name, sorted (SQLite: sqlite_master, leaving out its own
## tables; PostgreSQL: information_schema). For the dump tool.
func tables() -> PackedStringArray:
	return PackedStringArray()


## Writes a copy of the whole database to the file [param path] (an absolute
## or `user://` path), replacing any file there: a backup before a format
## migration (SQLite: VACUUM INTO, a consistent copy while open).
func backup_to(_path: String) -> Error:
	return ERR_UNAVAILABLE


## Sets the save format's version (see get_version).
func set_version(version: int) -> Error:
	return transaction([version_statement(version)])


## The statement that sets the format's version, to put in a transaction with
## the rows it describes (so a save is never half one version).
func version_statement(_version: int) -> Array:
	return []


## Waits for every queued transaction and returns the first error among them
## since the last flush (OK if none).
func flush() -> Error:
	return ERR_UNAVAILABLE
