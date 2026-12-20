extends GutTest
## Saves slice 5 (#40): the dump tool writes a save as readable text, for
## debugging (--dump-save). Logins' salts and hashes are never shown.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()


func test_a_save_is_written_table_by_table() -> void:
	assert_eq(store.transaction([
		["CREATE TABLE ships (id BIGINT PRIMARY KEY, name TEXT, x DOUBLE PRECISION)"],
		["INSERT INTO ships (id, name, x) VALUES (12, 'Hyperion', -2.5)"],
		["INSERT INTO ships (id, name, x) VALUES (3, 'Babylon 5', NULL)"],
		["CREATE TABLE players (name TEXT PRIMARY KEY, player_id BIGINT, salt TEXT, hash TEXT)"],
		["INSERT INTO players (name, player_id, salt, hash) VALUES ('Ivanova', 1, 'abc', 'def0123')"],
		["CREATE TABLE empty (id BIGINT PRIMARY KEY)"],
		store.version_statement(3),
	]), OK)
	assert_eq(SaveDump.text(store), "\n".join([
		"format 3",
		"",
		"== empty: 0 rows ==",
		"",
		"== players: 1 row ==",
		"name    | player_id | salt     | hash",
		"Ivanova | 1         | <hidden> | <hidden>",
		"",
		"== ships: 2 rows ==",
		"id | name      | x",
		"3  | Babylon 5 | NULL",
		"12 | Hyperion  | -2.5",
		"",
	]))


func test_an_empty_database_says_so() -> void:
	assert_eq(SaveDump.text(store), "format 0\n\n(no tables)\n")
