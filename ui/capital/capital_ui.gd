extends HBoxContainer
## The Launch button: a ready room console's HUD (bind_console), or the
## passenger HUD of a carrier with no ready room (HudLayer.show_passenger).
##
## In a ready room it is also the ship picker (hangars slice 3, #46): the
## stored ships we may take, from the server (HangarCapability.choices), each
## with its type and condition. Launch asks for the one picked (the first when
## none is). The list is asked for when shown and every REFRESH_SECONDS while
## it is; the server checks the pick whatever this shows.


signal request_launch

const REFRESH_SECONDS := 2.0

var _hangar: HangarCapability
var _list: ItemList
var _ids: Array[int] = []


## As a ready room's HUD: Launch asks the server to launch us from its ship,
## in the ship picked when the room has a hangar picker.
func bind_console(console: Console) -> void:
	var ship := console.ship()
	_hangar = console.get_capability(HangarCapability) as HangarCapability
	if _hangar == null:
		if ship:
			request_launch.connect(ship._on_capital_ui_request_launch)  # The passenger HUD's way.
		return
	_add_list()
	_hangar.choices_changed.connect(_show_choices)
	request_launch.connect(_launch_picked)
	_show_choices(_hangar.choices)
	# Bound before it is shown (HudLayer.show_console): ask once in the tree,
	# then on a timer of its own, which stops with it.
	var timer := Timer.new()
	timer.name = "Refresh"
	timer.wait_time = REFRESH_SECONDS
	timer.autostart = true
	timer.timeout.connect(_ask)
	add_child(timer)
	tree_entered.connect(_ask, CONNECT_DEFERRED)
	if is_inside_tree():
		_ask()


func _add_list() -> void:
	_list = ItemList.new()
	_list.name = "Ships"
	_list.custom_minimum_size = Vector2(420, 140)
	_list.select_mode = ItemList.SELECT_SINGLE
	_list.theme = preload("res://ui/menu_theme.tres")
	add_child(_list)
	move_child(_list, 0)  # Left of Launch.
	_list.item_activated.connect(func(_index: int) -> void: _launch_picked())


func _ask() -> void:
	if is_instance_valid(_hangar) and is_inside_tree() and is_visible_in_tree():
		_hangar.ask_choices()


func _show_choices(rows: Array) -> void:
	var picked := _picked_id()
	_list.clear()
	_ids.clear()
	for row: Dictionary in rows:
		_list.add_item(_row_text(row))
		_ids.append(int(row.id))
	var again := _ids.find(picked)
	if again >= 0:
		_list.select(again)
	$Launch.disabled = rows.is_empty()


## A row as shown: its type, condition and the hangar it launches from
## ("Aurora Starfury  #12  100%  Cobra Bay Hangar"), or a new ship.
static func _row_text(row: Dictionary) -> String:
	var kind := String(row.content_id).get_slice(":", 1).capitalize()
	if int(row.id) == 0:
		return "%s (new)" % kind
	var text := "%s  #%d  %d%%" % [kind, int(row.id), roundi(float(row.condition) * 100.0)]
	var hangar := String(row.get("hangar", ""))
	return text + ("  " + hangar if hangar else "")


## The ID of the ship picked: the one selected, else the first; 0 when none.
func _picked_id() -> int:
	var selected := _list.get_selected_items() if _list else PackedInt32Array()
	if not selected.is_empty() and selected[0] < _ids.size():
		return _ids[selected[0]]
	return _ids[0] if not _ids.is_empty() else 0


func _launch_picked() -> void:
	if is_instance_valid(_hangar):
		_hangar.ask_launch(_picked_id())


func _on_launch_pressed() -> void:
	Log.log(["Emmit signal: request_launch"], Log.MessageType.INFO)
	emit_signal("request_launch")
