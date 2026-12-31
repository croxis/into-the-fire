class_name SqliteSaveStore
extends SaveStore
## SaveStore on SQLite, through the godot-sqlite GDExtension (addons/godot-sqlite,
## built for doubles: documentation/sqlite.md).
##
## One writer thread owns the connection: it opens the database, runs every
## statement and closes it. The wrapper's SQLite object is not thread-safe, and
## SQLite's rule is one connection per thread, so no other thread ever touches
## it. Callers put jobs on a queue; execute(), query(), transaction() and flush()
## wait for theirs, queue_transaction() does not. The queue is first in, first
## out, so a query sees every write asked for before it.
##
## A file database runs in WAL mode (write-ahead log): readers are not blocked by
## the writer and a commit is one append. synchronous=NORMAL goes with it: a
## crash or power cut can lose the last commits but never corrupts the file.
##
## The thread runs on a separate _Writer object, not on the store: a running
## GDScript method keeps its object alive, so a store whose thread ran on itself
## could never be freed. This way a store dropped without close() still frees,
## and its _notification stops the thread.
##
## A store is used from one thread at a time (the main thread, in the game):
## the writer thread is its own, but open() and close() are not locked against
## calls made from elsewhere.

var _writer: _Writer
var _thread: Thread


func open(path: String, alone := false) -> Error:
	if _thread != null:
		return ERR_ALREADY_IN_USE
	if not ClassDB.class_exists(&"SQLite"):
		push_error("SqliteSaveStore: the godot-sqlite extension is not loaded")
		return ERR_UNAVAILABLE
	_writer = _Writer.new()
	_thread = Thread.new()
	var opened := _Writer.job(&"open", path)
	opened.alone = alone and path != ":memory:"
	_thread.start(_writer.run.bind(opened))
	opened.done.wait()
	if opened.result != OK:
		_thread.wait_to_finish()
		_thread = null
		_writer = null
	return opened.result


func close() -> void:
	if _thread == null:
		return
	_writer.post(_Writer.job(&"close"))
	_thread.wait_to_finish()
	var queued := _writer.take_queued_error()
	if queued != OK:
		push_error("SqliteSaveStore: a queued transaction failed (%s) and was closed unflushed" % error_string(queued))
	_thread = null
	_writer = null


func execute(sql: String, bindings: Array = []) -> Error:
	return _call(_Writer.job(&"execute", sql, bindings))


func query(sql: String, bindings: Array = []) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var job := _Writer.job(&"query", sql, bindings)
	if _call(job) == OK:
		rows.assign(job.rows)
	return rows


func query_later(sql: String, bindings: Array, done: Callable) -> void:
	if _thread == null:
		push_error("SqliteSaveStore: query_later() before open()")
		var none: Array[Dictionary] = []
		done.call_deferred(none)
		return
	var job := _Writer.job(&"query", sql, bindings)
	job.done = null
	job.answer = done
	_writer.post(job)


func transaction(statements: Array) -> Error:
	if not _valid(statements):
		return ERR_INVALID_PARAMETER
	return _call(_Writer.job(&"transaction", statements))


func queue_transaction(statements: Array, done := Callable()) -> void:
	if _thread == null:
		push_error("SqliteSaveStore: queue_transaction() before open()")
		return
	if not _valid(statements):
		return
	var job := _Writer.job(&"transaction", statements)
	job.done = null
	if done.is_valid():
		job.answer = done
	_writer.post(job)


func get_version() -> int:
	var rows := query("PRAGMA user_version")
	return int(rows[0].get("user_version", 0)) if rows.size() == 1 else 0


## The version the SQLite file at [param path] says it has, without opening it as a database
## (which could change it: open). 0: not such a file, in use (SaveLock: a file handle here would
## drop SQLite's locks), or its version is still only in its log.
static func version_in_file(path: String) -> int:
	if not FileAccess.file_exists(path) or SaveLock.is_held(path):
		return 0
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 100 or file.get_buffer(15).get_string_from_ascii() != "SQLite format 3":
		return 0
	file.big_endian = true
	file.seek(60)  # user_version, in the 100-byte header every SQLite database starts with.
	return file.get_32()


func has_table(table: String) -> bool:
	return not query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [table]).is_empty()


func has_column(table: String, column: String) -> bool:
	return not query("SELECT name FROM pragma_table_info(?) WHERE name = ?", [table, column]).is_empty()


func tables() -> PackedStringArray:
	var out := PackedStringArray()
	for row in query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"):
		out.append(String(row.name))
	return out


func backup_to(path: String) -> Error:
	# VACUUM INTO refuses an existing file. The file is written by SQLite, so
	# it needs an OS path, not user://.
	var os_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(os_path) and DirAccess.remove_absolute(os_path) != OK:
		return ERR_CANT_CREATE
	return execute("VACUUM INTO ?", [os_path])


func version_statement(version: int) -> Array:
	# A PRAGMA takes no bindings: the int is formatted in, never a string.
	# SQLite keeps user_version in the file header, inside the transaction.
	return ["PRAGMA user_version = %d" % version]


func flush() -> Error:
	var err := _call(_Writer.job(&"flush"))
	if _writer != null:
		var queued := _writer.take_queued_error()
		if err == OK:
			err = queued
	return err


func _notification(what: int) -> void:
	# A store dropped without close() still stops its thread. While a
	# RefCounted is being freed GDScript cannot call its own methods, so this
	# does close()'s work through the writer's.
	if what == NOTIFICATION_PREDELETE and _thread != null:
		_writer.post(_Writer.job(&"close"))
		_thread.wait_to_finish()


## Checked here, on the caller's thread: a malformed statement must never reach
## the writer thread, where a script error would leave the caller waiting.
func _valid(statements: Array) -> bool:
	for statement: Variant in statements:
		if not (statement is Array and statement.size() in [1, 2] and statement[0] is String
				and (statement.size() == 1 or statement[1] is Array)):
			push_error("SaveStore: a statement is [sql, bindings], not %s" % [statement])
			return false
	return true


func _call(job: Dictionary) -> Error:
	if _thread == null:
		push_error("SqliteSaveStore: %s before open()" % job.kind)
		return ERR_UNCONFIGURED
	_writer.post(job)
	job.done.wait()
	return job.result


## The job queue and the loop the writer thread runs. Only run() and what it
## calls touch the SQLite object.
class _Writer:
	extends RefCounted

	var _mutex := Mutex.new()
	## Posted once per job queued.
	var _jobs_ready := Semaphore.new()
	var _jobs: Array[Dictionary] = []
	## First error of a job nobody waited for (queue_transaction) since the
	## last take_queued_error().
	var _queued_error := OK

	## A job: what to run, a semaphore the caller waits on (null when nobody
	## waits), and the result the writer thread fills in before posting it. A
	## query_later, or a queue_transaction that wants to know, has an `answer`
	## instead, called on the main thread.
	static func job(kind: StringName, arg: Variant = null, bindings: Array = []) -> Dictionary:
		return {kind = kind, arg = arg, bindings = bindings, done = Semaphore.new(), result = OK, rows = []}

	func post(queued: Dictionary) -> void:
		_mutex.lock()
		_jobs.append(queued)
		_mutex.unlock()
		_jobs_ready.post()

	func take_queued_error() -> Error:
		_mutex.lock()
		var err := _queued_error
		_queued_error = OK
		_mutex.unlock()
		return err

	# --- Writer thread: everything below runs only there. ---

	func run(opened: Dictionary) -> void:
		var db: Object = ClassDB.instantiate(&"SQLite")
		# Before the save is touched, and let go only after it is closed.
		var lock := SaveLock.new()
		opened.result = lock.take(opened.arg) if opened.alone else OK
		if opened.result == OK:
			opened.result = _open(db, opened.arg)
			if opened.result != OK:
				lock.release()
		opened.done.post()
		if opened.result != OK:
			return
		while true:
			_jobs_ready.wait()
			_mutex.lock()
			var next: Dictionary = _jobs.pop_front()
			_mutex.unlock()
			if next.kind == &"close":
				db.close_db()
				lock.release()
				return
			next.result = _run_job(db, next)
			if next.done != null:
				next.done.post()
			elif next.has("answer"):
				# Its caller hears how it went, so flush doesn't report it.
				if next.kind == &"query":
					var rows: Array[Dictionary] = []
					if next.result == OK:
						rows.assign(next.rows)
					(next.answer as Callable).call_deferred(rows)
				else:
					(next.answer as Callable).call_deferred(next.result)
			elif next.result != OK:
				_mutex.lock()
				if _queued_error == OK:
					_queued_error = next.result
				_mutex.unlock()

	func _open(db: Object, path: String) -> Error:
		db.path = path
		db.default_extension = ""  # keep the path as given: no ".db" added
		db.verbosity_level = 0  # QUIET: SQL errors are still printed
		if not db.open_db():
			return ERR_CANT_OPEN
		if path != ":memory:":
			var mode: Array = db.query_result if db.query("PRAGMA journal_mode=WAL") else []
			if mode.is_empty() or mode[0].get("journal_mode") != "wal":
				push_error("SqliteSaveStore: %s refused WAL mode" % path)
				db.close_db()
				return ERR_CANT_OPEN
			db.query("PRAGMA synchronous=NORMAL")
		return OK

	func _run_job(db: Object, todo: Dictionary) -> Error:
		match todo.kind:
			&"execute":
				return OK if db.query_with_bindings(todo.arg, todo.bindings) else ERR_QUERY_FAILED
			&"query":
				if not db.query_with_bindings(todo.arg, todo.bindings):
					return ERR_QUERY_FAILED
				todo.rows = db.query_result
				return OK
			&"transaction":
				return _transaction(db, todo.arg)
			&"flush":
				return OK  # reached only once every job before it has run
		return ERR_INVALID_PARAMETER

	func _transaction(db: Object, statements: Array) -> Error:
		if not db.query("BEGIN"):
			return ERR_QUERY_FAILED
		for statement: Array in statements:
			var bindings: Array = statement[1] if statement.size() > 1 else []
			if not db.query_with_bindings(statement[0], bindings):
				db.query("ROLLBACK")
				return ERR_QUERY_FAILED
		if not db.query("COMMIT"):
			db.query("ROLLBACK")
			return ERR_QUERY_FAILED
		return OK
