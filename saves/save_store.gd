class_name SaveStore
extends RefCounted
## Where a world's saved game lives: one database per world (design doc, Saves).
## Game code reaches the database only through this interface, so a second
## backend (PostgreSQL, later) can replace SqliteSaveStore without touching it.
##
## Portable SQL only: BIGINT (int64) and TEXT columns, `?` bindings, plain
## BEGIN/COMMIT. No SQLite-only features in game logic (no blobs, no JSON
## functions, no `INSERT OR REPLACE`).
##
## A statement is `[sql, bindings]`, for example
## `["UPDATE ship SET credits = ? WHERE id = ?", [500, 7]]`.


## Opens (creating if needed) the database at `path`, an absolute or `user://`
## path, or ":memory:" for one that lives only as long as the store (tests).
func open(_path: String) -> Error:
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


## Runs `statements` as one transaction: all of them are written, or (if one
## fails) none are.
func transaction(_statements: Array) -> Error:
	return ERR_UNAVAILABLE


## Like transaction(), but returns at once; the write happens in the background
## (autosave). Queued work runs in order, before anything asked for later.
func queue_transaction(_statements: Array) -> void:
	pass


## Waits for every queued transaction and returns the first error among them
## since the last flush (OK if none).
func flush() -> Error:
	return ERR_UNAVAILABLE
