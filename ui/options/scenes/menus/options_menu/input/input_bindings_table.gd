@tool
extends InputActionsDeviceTable
## The addon's list of actions and their inputs, for bindings that can be cleared (#95): an
## action without any input stays listed, so it can be bound again. What is in use, and
## saving, are InputBindings' (input_options_menu.gd). Keys are named as in the help panel.


const StickNumbers := preload("res://ui/options/stick_numbers.gd")
const AxisTuning := preload("res://ui/options/axis_tuning.gd")
const AxisPanel := preload("res://ui/options/axis_panel.gd")
const InputBindings := preload("res://ui/options/input_bindings.gd")

## Whether this is a flight stick's list: its inputs are numbered, not named as a gamepad's,
## and the two directions of a flight axis are one entry (InputBindings.FLIGHT_AXES).
var numbered := false
## The gamepads plugged in, by device ID: a flight stick's list leaves out what they have.
## One of them can be the page's own device: a stick the game doesn't know by name.
var gamepads: Array[int] = []
## The flight stick whose page this is: its axes' direction and deadzone are set in the list.
var device := -1
var joy_name := ""

const _DIRECTION_WIDTH := 110.0
const _DEADZONE_WIDTH := 170.0
## {action: {direction, slider, number}}: a flight axis's own settings, beside its entries.
var _settings: Dictionary[StringName, Dictionary] = {}


## The input in the entry being edited, or null.
func editing_event() -> InputEvent:
	return button_input_event_map.get(_get_button_by_action(editing_action_name, editing_action_group))


## Whether the entry being edited is a whole flight axis.
func edits_axis() -> bool:
	return _is_axis(editing_action_name)


func _is_axis(action: StringName) -> bool:
	return numbered and action in InputBindings.FLIGHT_AXES


func _events_of(action: StringName) -> Array[InputEvent]:
	var events := InputBindings.axis_events(action) if _is_axis(action) else InputMap.action_get_events(action)
	if not numbered:
		return events
	return events.filter(func(event: InputEvent) -> bool:
			return not (InputEventHelper.is_joypad_event(event) and event.device in gamepads and event.device != device))


func _get_all_action_names(include_built_in := false) -> Array[StringName]:
	var names := super(include_built_in)
	if numbered:
		for head: StringName in InputBindings.FLIGHT_AXES:
			names.erase(InputBindings.FLIGHT_AXES[head][0])
	return names


func _get_action_readable_name(action: StringName) -> String:
	return InputBindings.stick_title(action) if _is_axis(action) else super(action)


## An entry's text: a flight axis's has no direction, unless it only has the one.
func _entry_text(event: InputEvent, action: StringName) -> String:
	if not (_is_axis(action) and event is InputEventJoypadMotion):
		return input_text(event)
	return "Axis %d" % (event.axis + 1) if InputBindings.has_whole_axis(event, action) else input_text(event) + " only"


func _refresh_action_group_names() -> void:
	super()
	if numbered:
		action_group_names.fill("Flight stick")


func input_text(event: InputEvent) -> String:
	if event is InputEventKey or event is InputEventMouseButton:
		return InputHints.key_text(event)
	if numbered:
		return InputHints.numbered_text(event)
	return InputEventHelper.get_text(event)


func _build_ui_list() -> void:
	_clear_list()
	_add_header()
	for action in _get_all_action_names(show_built_in_actions):
		_add_action_options(action, _get_action_readable_name(action), _events_of(action))
	_refresh_ui_list_button_content()


func _add_header() -> void:
	super()
	if numbered:
		var row: Node = %ParentBoxContainer.get_child(-1)
		for column: Array in [["Direction", _DIRECTION_WIDTH], ["Deadzone", _DEADZONE_WIDTH]]:
			var label := Label.new()
			label.text = column[0]
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.custom_minimum_size.x = column[1]
			row.add_child(label)


func _add_action_options(action: String, title: String, events: Array[InputEvent]) -> void:
	super(action, title, events)
	if not numbered:
		return
	var row: Node = %ParentBoxContainer.get_child(-1)
	if not _is_axis(action):
		for width: float in [_DIRECTION_WIDTH, _DEADZONE_WIDTH]:  # Keeps the columns in line.
			var gap := Control.new()
			gap.custom_minimum_size.x = width
			row.add_child(gap)
		return
	var direction := Button.new()
	direction.toggle_mode = true
	direction.custom_minimum_size.x = _DIRECTION_WIDTH
	direction.tooltip_text = AxisPanel.INVERT_TIP
	direction.toggled.connect(func(on: bool) -> void: _set_axis(action, "invert", on))
	row.add_child(direction)
	var box := HBoxContainer.new()
	box.custom_minimum_size.x = _DEADZONE_WIDTH
	var slider := HSlider.new()
	slider.max_value = 0.5
	slider.step = 0.01
	slider.scrollable = false
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(value: float) -> void: _set_axis(action, "deadzone", value))
	var number := Label.new()
	number.custom_minimum_size.x = 48
	box.add_child(slider)
	box.add_child(number)
	row.add_child(box)
	_settings[action] = {"direction": direction, "slider": slider, "number": number}


## The axes this stick has on [param action], in the list's order.
func _axes_on(action: StringName) -> Array[int]:
	var axes: Array[int] = []
	for event in _events_of(action):
		if event is InputEventJoypadMotion and event.device in [-1, device]:
			axes.append(event.axis)
	return axes


## Every axis in the entry gets it. Another entry can have the same axis, so all are shown again.
func _set_axis(action: StringName, setting: String, value: Variant) -> void:
	for axis in _axes_on(action):
		AxisTuning.set_tuning(joy_name, axis, setting, value)
	_show_settings()


func _show_settings() -> void:
	for action in _settings:
		var axes := _axes_on(action)
		var row := _settings[action]
		row.direction.disabled = axes.is_empty() or joy_name == ""
		row.slider.editable = not row.direction.disabled
		if row.direction.disabled:
			row.direction.text = ""
			row.number.text = ""
			continue
		var tuning := AxisTuning.tuning_of(joy_name, axes[0])
		row.direction.set_pressed_no_signal(tuning.invert)
		row.direction.text = AxisPanel.invert_text(tuning.invert)
		row.slider.set_value_no_signal(tuning.deadzone)
		row.number.text = "%d%%" % roundi(tuning.deadzone * 100.0)


func _refresh_ui_list_button_content() -> void:
	for action in _get_all_action_names(show_built_in_actions):
		for group in action_groups:
			_clear_button(action, group)
		var events := _events_of(action)
		for event in events:
			var group := _get_available_event_device_group(event, events)
			if group != -1:
				_update_assigned_inputs_and_button(action, group, event)
	_show_settings()


func _update_assigned_inputs_and_button(action_name: String, action_group: int, input_event: InputEvent) -> void:
	var button := _get_button_by_action(action_name, action_group)
	if button == null:
		return
	button.icon = input_icon_mapper.get_icon(input_event) if input_icon_mapper and not numbered else null
	button.text = _entry_text(input_event, action_name) if button.icon == null else ""
	button_readable_input_map[button] = _entry_text(input_event, action_name)
	button_input_event_map[button] = input_event


## The addon's own record of what is in use, by name alone: not used.
func _add_assigned_input_event(_input_event: InputEvent, _action_name: String) -> void:
	pass


## The column [param input_event] goes in: each of the action's inputs takes the first free
## one for its device, and an unplugged flight stick's none (-1). The addon puts all of them in the first of two alike.
func _get_available_event_device_group(input_event: InputEvent, input_events: Array[InputEvent]) -> int:
	var taken: Array[int] = []
	for event in input_events:
		if event.device >= StickNumbers.WAITING:
			if event == input_event:
				return -1
			continue
		var kinds: Array = INPUT_HELPER_DEVICE_NAME_ENUMS_MAP[InputEventHelper.get_input_device_name(event)]
		var column := -1
		for i in action_group_input_devices.size():
			if action_group_input_devices[i] in kinds and not i in taken:
				column = i
				break
		if event == input_event:
			return column
		taken.append(column)
	return -1
