@tool
extends InputActionsDeviceTable
## The addon's list of actions and their inputs, for bindings that can be cleared (#95): an
## action without any input stays listed, so it can be bound again. What is in use, and
## saving, are InputBindings' (input_options_menu.gd). Keys are named as in the help panel.


const StickNumbers := preload("res://ui/options/stick_numbers.gd")


## The input in the entry being edited, or null.
func editing_event() -> InputEvent:
	return button_input_event_map.get(_get_button_by_action(editing_action_name, editing_action_group))


static func input_text(event: InputEvent) -> String:
	if event is InputEventKey or event is InputEventMouseButton:
		return InputHints.key_text(event)
	return InputEventHelper.get_text(event)


func _build_ui_list() -> void:
	_clear_list()
	_add_header()
	for action in _get_all_action_names(show_built_in_actions):
		_add_action_options(action, _get_action_readable_name(action), InputMap.action_get_events(action))
	_refresh_ui_list_button_content()


func _refresh_ui_list_button_content() -> void:
	for action in _get_all_action_names(show_built_in_actions):
		for group in action_groups:
			_clear_button(action, group)
		var events := InputMap.action_get_events(action)
		for event in events:
			var group := _get_available_event_device_group(event, events)
			if group != -1:
				_update_assigned_inputs_and_button(action, group, event)


func _update_assigned_inputs_and_button(action_name: String, action_group: int, input_event: InputEvent) -> void:
	var button := _get_button_by_action(action_name, action_group)
	if button == null:
		return
	button.icon = input_icon_mapper.get_icon(input_event) if input_icon_mapper else null
	button.text = input_text(input_event) if button.icon == null else ""
	button_readable_input_map[button] = input_text(input_event)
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
