class_name SaveDump
extends RefCounted
## Writes a world's save as readable text, for debugging (saves slice 5, #40;
## the --dump-save flag). Every table, sorted by name; its rows in column
## order (ORDER BY each column), so two dumps of the same save compare line by
## line. Logins' salts and hashes are never shown (they must never be logged).

## Columns shown as <hidden>, by table.
const HIDDEN := {"players": ["salt", "hash"]}


## [param store]'s save as text: its format, then each table as a header line
## and aligned columns.
static func text(store: SaveStore) -> String:
	var lines := PackedStringArray(["format %d" % store.get_version(), ""])
	var tables := store.tables()
	if tables.is_empty():
		lines.append("(no tables)")
		lines.append("")
	for table in tables:
		_table(store, table, lines)
	return "\n".join(lines)


static func _table(store: SaveStore, table: String, lines: PackedStringArray) -> void:
	var quoted := '"%s"' % table.replace('"', '""')  # Names come from the file: never trusted.
	var rows := store.query("SELECT * FROM " + quoted)
	if not rows.is_empty():
		var order := PackedStringArray()
		for i in rows[0].size():
			order.append(str(i + 1))
		rows = store.query("SELECT * FROM %s ORDER BY %s" % [quoted, ", ".join(order)])
	lines.append("== %s: %d row%s ==" % [table, rows.size(), "" if rows.size() == 1 else "s"])
	if rows.is_empty():
		lines.append("")
		return
	var columns: Array = rows[0].keys()
	var hidden: Array = HIDDEN.get(table, [])
	var cells: Array[PackedStringArray] = [PackedStringArray(columns)]
	for row in rows:
		var cell := PackedStringArray()
		for column: String in columns:
			var value: Variant = row[column]
			cell.append("<hidden>" if column in hidden else ("NULL" if value == null else str(value)))
		cells.append(cell)
	var widths := []
	for c in columns.size():
		widths.append(cells.map(func(r: PackedStringArray) -> int: return r[c].length()).max())
	for cell in cells:
		var padded := PackedStringArray()
		for c in columns.size():
			padded.append(cell[c].rpad(widths[c]))
		lines.append(" | ".join(padded).strip_edges(false, true))
	lines.append("")
