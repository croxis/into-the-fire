class_name InputHints
extends RefCounted
## The player's own bindings in words, for the help panel (HelpPanel, #99): what to press
## for an action on the device they are using. Reads Godot's InputMap each time it is
## asked, so a rebind shows at once.
##
## A controller's buttons are named as on the pad in hand (ControllerLayouts); a flight
## stick's by number, as on its page of the key bindings screen.

## The device to name: keyboard and mouse, or the pad with this device ID.
const KEYBOARD := -1

const _KEY_NAMES := {
	KEY_LEFT: "Left arrow", KEY_RIGHT: "Right arrow", KEY_UP: "Up arrow", KEY_DOWN: "Down arrow",
}
const _MOUSE_NAMES := {
	MOUSE_BUTTON_LEFT: "Left mouse", MOUSE_BUTTON_RIGHT: "Right mouse", MOUSE_BUTTON_MIDDLE: "Middle mouse",
	MOUSE_BUTTON_WHEEL_UP: "Wheel up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel down",
}

const _HATS := {
	JOY_BUTTON_DPAD_UP: "Hat up", JOY_BUTTON_DPAD_DOWN: "Hat down",
	JOY_BUTTON_DPAD_LEFT: "Hat left", JOY_BUTTON_DPAD_RIGHT: "Hat right",
}


## The device [param event] comes from: KEYBOARD, a pad's ID, or [param current] when it
## says nothing: the mouse moving, or a stick barely off its middle.
static func device_of(event: InputEvent, current: int) -> int:
	if event is InputEventKey or event is InputEventMouseButton:
		return KEYBOARD
	if event is InputEventJoypadButton:
		return event.device
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		return event.device
	return current


## What to press for [param actions] together on [param device], each named once:
## ["W", "A", "S", "D"], or ["Left stick"] when they are one stick's directions. An action
## without an input there is left out. [param layout] is the pad's (ControllerLayouts).
static func texts(actions: Array, device: int, layout := ControllerLayouts.XBOX) -> PackedStringArray:
	var out := PackedStringArray()
	var controls := {}  # Pad control ID -> how many of the actions are on it.
	var parts: Array[Dictionary] = []
	for action: StringName in actions:
		var event := event_for(action, device)
		if event == null:
			continue
		var part := _pad_part(event, layout) if device != KEYBOARD else {"text": key_text(event), "control": ""}
		parts.append(part)
		controls[part.control] = controls.get(part.control, 0) + 1
	for part in parts:
		var whole: bool = part.control != "" and controls[part.control] > 1
		var text: String = part.control if whole else part.text
		if not text in out:
			out.append(text)
	return out


## The first input of [param action] that [param device] can send, or null.
static func event_for(action: StringName, device: int) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for event in InputMap.action_get_events(action):
		var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
		if device == KEYBOARD:
			if not pad:
				return event
		elif pad and (event.device == -1 or event.device == device):  # As InputMap matches them.
			return event
	return null


## A key or mouse button as printed on it: "Shift", "]", "Left mouse".
static func key_text(event: InputEvent) -> String:
	var button := event as InputEventMouseButton
	if button:
		return _MOUSE_NAMES.get(button.button_index, "Mouse %d" % button.button_index)
	var key := event as InputEventKey
	if key == null:
		return event.as_text()
	var code := key.keycode
	if key.physical_keycode != KEY_NONE:
		code = key.physical_keycode
		if DisplayServer.get_name() != "headless":  # The key there on the player's keyboard.
			var local := DisplayServer.keyboard_get_keycode_from_physical(code)
			code = local if local != KEY_NONE else code
	var text: String = _KEY_NAMES.get(code, "")
	if text == "":
		text = String.chr(code) if code > KEY_SPACE and code < 127 else OS.get_keycode_string(code)
	for modifier: Array in [[key.shift_pressed, "Shift"], [key.alt_pressed, "Alt"], [key.ctrl_pressed, "Ctrl"]]:
		if modifier[0] and text != modifier[1]:
			text = "%s+%s" % [modifier[1], text]
	return text


## {text: "Left stick up", control: "Left stick"}: control is "" for a plain button.
static func _pad_part(event: InputEvent, layout: StringName) -> Dictionary:
	for control: Dictionary in ControllerLayouts.get_layout(layout).controls:
		for slot: Dictionary in control.slots:
			if ControllerBindings.slot_matches(slot, event):
				if slot.label == "":
					return {"text": control.name, "control": ""}
				return {"text": "%s %s" % [control.name, String(slot.label).to_lower()],
						"control": "" if slot.label == "Click" else control.name}
	# A gamepad's input that its layout leaves out, or a flight stick's: worded as on its page of the key bindings screen, and its two main axes
	# together just "Stick".
	var motion := event as InputEventJoypadMotion
	return {"text": numbered_text(event) if layout == ControllerLayouts.STICK else InputEventHelper.get_text(event),
			"control": "Stick" if motion and motion.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] else ""}


## A flight stick's input by number, from 1 as on the stick and in other games. Godot sends a
## hat as buttons 11 to 14, which a stick with that many buttons has too.
static func numbered_text(event: InputEvent) -> String:
	var motion := event as InputEventJoypadMotion
	if motion:
		return "Axis %d %s" % [motion.axis + 1, "+" if motion.axis_value > 0.0 else "-"]
	var index := (event as InputEventJoypadButton).button_index
	var text := "Button %d" % (index + 1)
	return "%s / %s" % [_HATS[index], text] if index in _HATS else text
