class_name DeviceBindingsMenu
extends VBoxContainer
## Keybindings one input device at a time. Arrows at the top step through
## Keyboard & Mouse and every connected gamepad. A gamepad page shows a picture of
## that kind of pad with what each control does; press a control to change it.
##
## This is a prototype beside the addon's own keybinding screen
## (input_options_menu.tscn), not a replacement: nothing links to it yet.
## Keyboard & Mouse reuses that screen as it is, so rebinding, conflict checks and
## saving behave exactly as they do there.

const KEYBOARD_SCENE := "res://ui/options/scenes/menus/options_menu/input/input_options_menu.tscn"
const NO_ACTION_TEXT := "(nothing)"

## Keyboard & Mouse columns shown on the keyboard page (see InputActionsDeviceTable).
const KEYBOARD_COLUMNS: Array[int] = [1, 1]

var bindings := ControllerBindings.new()
## Scene used for the Keyboard & Mouse page; empty for none (tests: the addon's
## input list asks the display server for key names, which a headless run lacks).
var keyboard_scene_path := KEYBOARD_SCENE

var _pages: Array[Dictionary] = []
var _page := 0
## Layout the player picked for a pad page, by page key; otherwise it is guessed from the pad's name.
var _layout_choice: Dictionary = {}

var _previous := Button.new()
var _next := Button.new()
var _title := Label.new()
var _layout_picker := OptionButton.new()
var _hint := Label.new()
var _keyboard_page: Control
var _diagram := ControllerDiagram.new()

var _edit_dialog := ConfirmationDialog.new()
var _slot_picker := OptionButton.new()
var _action_picker := OptionButton.new()
var _editing: Dictionary
var _message := AcceptDialog.new()


## The pages for a set of pads, {device id: name}: Keyboard & Mouse first, then
## one per pad. With no pad connected there is still one gamepad page, so the
## layout can be looked at and edited without a pad plugged in.
static func pages_for(pads: Dictionary) -> Array[Dictionary]:
	var pages: Array[Dictionary] = [{kind = &"keyboard", title = "Keyboard & Mouse", key = "keyboard"}]
	if pads.is_empty():
		pages.append({kind = &"gamepad", title = "Gamepad (none connected)", key = "none",
				layout = ControllerLayouts.XBOX})
	for device: int in pads:
		var pad_name: String = pads[device]
		pages.append({kind = &"gamepad", title = pad_name, key = "%d:%s" % [device, pad_name],
				layout = ControllerLayouts.layout_for_joy_name(pad_name)})
	return pages


func _ready() -> void:
	_build()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_refresh_pages()


func _build() -> void:
	var header := HBoxContainer.new()
	add_child(header)
	_previous.text = "<"
	_previous.pressed.connect(_step.bind(-1))
	header.add_child(_previous)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(_title)
	_next.text = ">"
	_next.pressed.connect(_step.bind(1))
	header.add_child(_next)
	_layout_picker.tooltip_text = "Picture and button names to use for this pad"
	for id in ControllerLayouts.layout_ids():
		_layout_picker.add_item(ControllerLayouts.get_layout(id).title)
		_layout_picker.set_item_metadata(_layout_picker.item_count - 1, id)
	_layout_picker.item_selected.connect(_on_layout_picked)
	header.add_child(_layout_picker)

	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.modulate = Color(1, 1, 1, 0.6)
	add_child(_hint)

	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	_diagram.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diagram.control_pressed.connect(_open_editor)
	body.add_child(_diagram)
	if not keyboard_scene_path.is_empty():
		_keyboard_page = (load(keyboard_scene_path) as PackedScene).instantiate()
		var table: InputActionsDeviceTable = _keyboard_page.get_node("%InputActionsDeviceTable")
		table.action_group_input_devices = KEYBOARD_COLUMNS.duplicate()
		_keyboard_page.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.add_child(_keyboard_page)

	_edit_dialog.ok_button_text = "Set"
	var form := VBoxContainer.new()
	_slot_picker.item_selected.connect(_on_slot_picked)
	form.add_child(_slot_picker)
	form.add_child(_action_picker)
	_edit_dialog.add_child(form)
	_edit_dialog.confirmed.connect(_on_edit_confirmed)
	add_child(_edit_dialog)
	add_child(_message)


func _connected_pads() -> Dictionary:
	var pads := {}
	for device in Input.get_connected_joypads():
		pads[device] = Input.get_joy_name(device)
	return pads


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	_refresh_pages()


func _refresh_pages() -> void:
	var old_key: String = _pages[_page].key if _page < _pages.size() else ""
	_pages = pages_for(_connected_pads())
	_page = 0
	for i in _pages.size():
		if _pages[i].key == old_key:
			_page = i
	_show_page()


func _step(direction: int) -> void:
	_page = posmod(_page + direction, _pages.size())
	_show_page()


func _show_page() -> void:
	var page := _pages[_page]
	_title.text = "%s    (%d of %d)" % [page.title, _page + 1, _pages.size()]
	_previous.disabled = _pages.size() < 2
	_next.disabled = _pages.size() < 2
	var is_pad: bool = page.kind == &"gamepad"
	if _keyboard_page:
		_keyboard_page.visible = not is_pad
	_diagram.visible = is_pad
	_layout_picker.visible = is_pad
	_hint.visible = is_pad
	if not is_pad:
		return
	var layout_id: StringName = _layout_choice.get(page.key, page.layout)
	for i in _layout_picker.item_count:
		if _layout_picker.get_item_metadata(i) == layout_id:
			_layout_picker.select(i)
	_hint.text = "Connect a gamepad to see its own layout." if page.key == "none" \
			else "Layout guessed from the pad's name; change it at the right if it is wrong."
	_diagram.show_layout(ControllerLayouts.get_layout(layout_id), bindings)


func _on_layout_picked(index: int) -> void:
	_layout_choice[_pages[_page].key] = _layout_picker.get_item_metadata(index)
	_show_page()


func _open_editor(control: Dictionary) -> void:
	_editing = control
	_edit_dialog.title = "Change %s" % control.name
	_slot_picker.clear()
	for slot: Dictionary in control.slots:
		_slot_picker.add_item(String(slot.label) if not String(slot.label).is_empty() else control.name)
	_slot_picker.visible = control.slots.size() > 1
	_action_picker.clear()
	_action_picker.add_item(NO_ACTION_TEXT)
	for action in bindings.actions():
		_action_picker.add_item(ControllerBindings.action_title(action))
		_action_picker.set_item_metadata(_action_picker.item_count - 1, action)
	_select_current_action()
	_edit_dialog.popup_centered()


func _on_slot_picked(_index: int) -> void:
	_select_current_action()


## Preselects the action the chosen slot is bound to now.
func _select_current_action() -> void:
	var bound := bindings.actions_on(_editing.slots[_slot_picker.selected])
	_action_picker.select(0)
	if bound.is_empty():
		return
	for i in range(1, _action_picker.item_count):
		if _action_picker.get_item_metadata(i) == bound[0]:
			_action_picker.select(i)


func _on_edit_confirmed() -> void:
	var slot: Dictionary = _editing.slots[_slot_picker.selected]
	var action: StringName = &""
	if _action_picker.selected > 0:
		action = _action_picker.get_item_metadata(_action_picker.selected)
	var problem := bindings.bind(slot, action)
	if not problem.is_empty():
		_message.dialog_text = problem
		_message.popup_centered()
	_diagram.refresh()
