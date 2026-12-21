extends GutTest
## SaveStore (saves slice 1): a world's saved game is one SQLite database,
## reached only through SaveStore. SqliteSaveStore's writer thread owns the
## connection. Tests use an in-memory database (":memory:"), never a file.

## 2^53 + 1: the first integer a double (a JSON number, a float column) cannot
## hold, so it proves the value crossed as an int64 the whole way.
const BEYOND_DOUBLE := 9007199254740993

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(store.execute("CREATE TABLE ship (id BIGINT PRIMARY KEY, name TEXT, credits BIGINT)"), OK)


func after_each() -> void:
	store.close()


func test_a_row_round_trips_including_an_int64_above_2_pow_53() -> void:
	assert_eq(store.execute("INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)",
			[7, "Starfury Alpha 1", BEYOND_DOUBLE]), OK)
	var rows := store.query("SELECT id, name, credits FROM ship WHERE id = ?", [7])
	assert_eq(rows.size(), 1)
	assert_eq(rows[0].id, 7)
	assert_eq(rows[0].name, "Starfury Alpha 1")
	assert_typeof(rows[0].credits, TYPE_INT)
	assert_eq(rows[0].credits, BEYOND_DOUBLE)
	assert_eq(store.query("SELECT credits FROM ship WHERE credits = ?", [BEYOND_DOUBLE]).size(), 1,
			"a binding keeps every bit too")


func test_a_transaction_writes_all_of_its_statements() -> void:
	assert_eq(store.transaction([
		["INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)", [1, "a", 10]],
		["INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)", [2, "b", 20]],
	]), OK)
	assert_eq(store.query("SELECT id FROM ship ORDER BY id").map(func(r): return r.id), [1, 2])


func test_a_failed_transaction_writes_nothing() -> void:
	var err := store.transaction([
		["INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)", [1, "a", 10]],
		["INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)", [1, "same id", 20]],
	])
	assert_ne(err, OK)
	assert_engine_error("SQL error", "the wrapper reports the failing statement")
	assert_eq(store.query("SELECT id FROM ship").size(), 0, "the first insert was rolled back")
	assert_eq(store.execute("INSERT INTO ship (id, name, credits) VALUES (?, ?, ?)", [1, "a", 10]), OK,
			"the store is usable after a rollback")


func test_queued_transactions_are_written_in_order_by_flush() -> void:
	store.queue_transaction([["INSERT INTO ship (id, name, credits) VALUES (1, 'a', 1)", []]])
	store.queue_transaction([["UPDATE ship SET credits = 2 WHERE id = 1", []]])
	assert_eq(store.flush(), OK)
	assert_eq(store.query("SELECT credits FROM ship")[0].credits, 2)


func test_a_queued_transactions_error_is_reported_by_flush() -> void:
	store.queue_transaction([["INSERT INTO nowhere VALUES (1)", []]])
	assert_eq(store.flush(), ERR_QUERY_FAILED)
	assert_engine_error("SQL error")
	assert_eq(store.flush(), OK, "reported once")


func test_a_malformed_statement_is_refused_without_stopping_the_store() -> void:
	assert_eq(store.transaction([["INSERT INTO ship (id) VALUES (1)", []], []]), ERR_INVALID_PARAMETER)
	assert_push_error("SaveStore")
	assert_eq(store.transaction(["not a statement"]), ERR_INVALID_PARAMETER)
	assert_push_error("SaveStore")
	assert_eq(store.query("SELECT id FROM ship").size(), 0, "nothing ran, and the writer is still there")


func test_opening_twice_is_refused() -> void:
	assert_eq(store.open(":memory:"), ERR_ALREADY_IN_USE)


func test_a_store_dropped_without_close_stops_its_thread() -> void:
	var dropped := SqliteSaveStore.new()
	dropped.open(":memory:")
	var watch: WeakRef = weakref(dropped)
	dropped = null
	assert_null(watch.get_ref(), "freed at once: the writer thread holds no reference to it")


func test_a_file_database_uses_write_ahead_logging() -> void:
	var path := OS.get_user_data_dir().path_join("test_save_store_%d.db" % Time.get_ticks_usec())
	var on_disk := SqliteSaveStore.new()
	assert_eq(on_disk.open(path), OK)
	assert_eq(on_disk.query("PRAGMA journal_mode")[0].journal_mode, "wal")
	on_disk.close()
	for suffix in ["", "-wal", "-shm"]:
		DirAccess.remove_absolute(path + suffix)


func test_a_later_query_answers_on_the_main_thread_with_every_write_queued_before_it() -> void:
	store.queue_transaction([["INSERT INTO ship (id, name, credits) VALUES (1, 'a', ?)", [BEYOND_DOUBLE]]])
	var got := []
	var on_main := []
	store.query_later("SELECT credits FROM ship WHERE id = ?", [1], func(rows: Array[Dictionary]) -> void:
		got.append(rows)
		on_main.append(OS.get_thread_caller_id() == OS.get_main_thread_id()))
	assert_eq(got, [], "it returns at once, before the answer")
	store.flush()
	await wait_process_frames(2)
	assert_eq(got, [[{"credits": BEYOND_DOUBLE}]])
	assert_eq(on_main, [true])


func test_a_later_query_that_fails_answers_empty_and_blames_no_save() -> void:
	var got := []
	store.query_later("SELECT * FROM no_such_table", [], func(rows: Array[Dictionary]) -> void: got.append(rows))
	assert_eq(store.flush(), OK, "flush reports failed writes, not failed reads")
	await wait_process_frames(2)
	assert_engine_error("SQL error")
	assert_eq(got, [[]])
