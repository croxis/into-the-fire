class_name DeviceBindingsMenu
extends VBoxContainer
## Keybindings one input device at a time. Arrows at the top step through
## Keyboard & Mouse and every connected gamepad. A gamepad page shows a picture of
## that kind of pad with what each control does; press a control to change it.
##
## Keyboard & Mouse, and flight sticks, are the addon's list of actions with our changes
## (input_options_menu.tscn). Every page asks the same question about an input in use.

const KEYBOARD_SCENE := "res://ui/options/scenes/menus/options_menu/input/input_options_menu.tscn"
const Prompt := preload("res://ui/options/binding_conflict_prompt.gd")
const CLEAR_ACTION := &"clear"
const NO_ACTION_TEXT := "(nothing)"

## Keyboard & Mouse columns shown on the keyboard page (see InputActionsDeviceTable).
const KEYBOARD_COLUMNS: Array[int] = [1, 1]
## Gamepad columns on a flight stick's page: raw sticks are listed, not drawn.
const STICK_COLUMNS: Array[int] = [4, 4]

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
var _invert_pitch := CheckBox.new()
var _keyboard_page: Control
var _stick_page: Control
var _diagram := ControllerDiagram.new()

var _edit_dialog := ConfirmationDialog.new()
var _slot_picker := OptionButton.new()
var _action_picker := OptionButton.new()
var _editing: Dictionary
var _clear_button: Button
## Asks about an input in use.
var prompt := Prompt.new()
var _slot: Dictionary  # What the prompt is about.
var _action := &""
## The keyboard's and the flight stick's lists.
var _lists: Array[Control] = []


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
	_invert_pitch.text = "Invert pitch: push down to point the nose up"
	_invert_pitch.tooltip_text = "Flips the stick's up and down. Applies to every gamepad."
	_invert_pitch.toggled.connect(ControllerBindings.set_invert_pitch)
	add_child(_invert_pitch)

	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	_diagram.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diagram.control_pressed.connect(_open_editor)
	body.add_child(_diagram)
	if not keyboard_scene_path.is_empty():
		_keyboard_page = _table_menu(KEYBOARD_COLUMNS)
		_keyboard_page.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.add_child(_keyboard_page)
		_stick_page = _make_stick_page()
		_stick_page.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.add_child(_stick_page)

	_edit_dialog.ok_button_text = "Set"
	var form := VBoxContainer.new()
	_slot_picker.item_selected.connect(_on_slot_picked)
	form.add_child(_slot_picker)
	form.add_child(_action_picker)
	_edit_dialog.add_child(form)
	_edit_dialog.confirmed.connect(_on_edit_confirmed)
	_clear_button = _edit_dialog.add_button("Clear", false, CLEAR_ACTION)
	_edit_dialog.custom_action.connect(_on_edit_action)
	add_child(_edit_dialog)
	prompt.answered.connect(_on_answered)
	add_child(prompt)


## The addon's keybinding screen, showing the given device columns.
func _table_menu(columns: Array[int]) -> Control:
	var menu: Control = (load(keyboard_scene_path) as PackedScene).instantiate()
	var table: InputActionsDeviceTable = menu.get_node("%InputActionsDeviceTable")
	table.action_group_input_devices = columns.duplicate()
	menu.connect(&"changed", _show_changes)
	_lists.append(menu)
	return menu


## Every page shows the same bindings, so a change on one can show on another.
func _show_changes() -> void:
	for list in _lists:
		list.call(&"refresh")
	_diagram.refresh()


## A flight stick's page: a generic picture, and the list to the right of it.
func _make_stick_page() -> Control:
	var page := HBoxContainer.new()
	var picture := TextureRect.new()
	picture.texture = load(ControllerLayouts.get_layout(ControllerLayouts.STICK).picture) as Texture2D
	picture.custom_minimum_size = Vector2(240, 240)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picture.modulate = ControllerDiagram.PICTURE_TINT
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	margin.add_child(picture)
	page.add_child(margin)
	var list := _table_menu(STICK_COLUMNS)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(list)
	return page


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
	bindings.sticks.assign(Input.get_connected_joypads().filter(func(device: int) -> bool:
			return ControllerLayouts.layout_for_joy_name(Input.get_joy_name(device)) == ControllerLayouts.STICK))
	_page = 0
	for i in _pages.size():
		if _pages[i].key == old_key:
			_page = i
	_show_page()


func _step(direction: int) -> void:
	_page = posmod(_page + direction, _pages.size())
	_show_page()


func _show_page() -> void:
	_show_changes()
	var page := _pages[_page]
	_title.text = "%s    (%d of %d)" % [page.title, _page + 1, _pages.size()]
	_previous.disabled = _pages.size() < 2
	_next.disabled = _pages.size() < 2
	var is_pad: bool = page.kind == &"gamepad"
	if _keyboard_page:
		_keyboard_page.visible = not is_pad
	_layout_picker.visible = is_pad
	_hint.visible = is_pad
	_invert_pitch.visible = is_pad
	if is_pad:
		_invert_pitch.set_pressed_no_signal(ControllerBindings.invert_pitch())
	if not is_pad:
		_diagram.visible = false
		if _stick_page:
			_stick_page.visible = false
		return
	var layout_id: StringName = _layout_choice.get(page.key, page.layout)
	var layout := ControllerLayouts.get_layout(layout_id)
	var as_list: bool = layout.get("list", false) and _stick_page != null
	_diagram.visible = not as_list
	if _stick_page:
		_stick_page.visible = as_list
	for i in _layout_picker.item_count:
		if _layout_picker.get_item_metadata(i) == layout_id:
			_layout_picker.select(i)
	if as_list:
		_hint.text = "Press an entry, then press a button or move an axis on your device."
	elif page.key == "none":
		_hint.text = "Connect a gamepad to see its own layout."
	else:
		_hint.text = "Layout guessed from the device's name; change it at the right if it is wrong."
	if not as_list:
		_diagram.show_layout(layout, bindings)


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
	_clear_button.disabled = bound.is_empty()
	_action_picker.select(0)
	if bound.is_empty():
		return
	for i in range(1, _action_picker.item_count):
		if _action_picker.get_item_metadata(i) == bound[0]:
			_action_picker.select(i)


func _on_edit_action(action: StringName) -> void:
	if action == CLEAR_ACTION:
		_edit_dialog.hide()
		_bind(_editing.slots[_slot_picker.selected], &"")


func _on_edit_confirmed() -> void:
	_slot = _editing.slots[_slot_picker.selected]
	_action = &""
	if _action_picker.selected > 0:
		_action = _action_picker.get_item_metadata(_action_picker.selected)
	var event := ControllerBindings.make_event(_slot)
	if _action != &"" and not bindings.already_does(event, _action):
		var others := bindings.clashes(event, _action)
		if not others.is_empty():
			prompt.ask(("%s %s" % [_editing.name, String(_slot.label).to_lower()]).strip_edges(),
					others.map(ControllerBindings.action_title), ControllerBindings.action_title(_action))
			return
	_bind(_slot, _action)


func _on_answered(choice: Prompt.Choice) -> void:
	if choice != Prompt.Choice.CANCEL:
		_bind(_slot, _action, choice == Prompt.Choice.REPLACE)


func _bind(slot: Dictionary, action: StringName, replace := true) -> void:
	bindings.bind(slot, action, replace)
	_show_changes()
