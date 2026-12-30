@tool
extends "res://addons/maaacks_options_menus/base/nodes/menus/options_menu/input/key_assignment_window.gd"
## The addon's window that waits for a new input, with a Clear button (#95). Whatever is
## pressed while it listens becomes the binding, so it stops after LISTEN_TIME and moves to
## its buttons: then they can be reached with the keyboard or stick being bound too.

signal clear_pressed

const LISTEN_TIME := 5.0
## How far a flight stick's axis has to move to be chosen, of 2 from end to end.
const TRAVEL := 0.4

var clear_button := Button.new()
var listen_button := Button.new()
## Whether the entry has a binding to clear. Set before showing.
var can_clear := false:
	set(value):
		can_clear = value
		clear_button.disabled = not value
## Whether a flight stick's inputs are being bound (InputHints.numbered_text).
var numbered := false
## Whether only an axis will do: for both directions of a flight action at once.
var axes_only := false

var _left := 0.0
## Where each axis of a flight stick was when first heard: {Vector2i(device, axis): value}.
var _from: Dictionary[Vector2i, float] = {}


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	listen_button.text = "Listen again"
	listen_button.pressed.connect(input_text_edit.grab_focus)
	clear_button.text = "Clear"
	clear_button.pressed.connect(_on_clear_pressed)
	menu_buttons.add_child(listen_button)
	menu_buttons.add_child(clear_button)
	menu_buttons.move_child(listen_button, 0)
	menu_buttons.move_child(clear_button, 1)
	# Moving between the buttons must not end up in what listens: only a click or Listen again.
	input_text_edit.focus_mode = Control.FOCUS_CLICK
	close_button.focus_neighbor_top = ^""
	confirm_button.hide()  # The first press is the choice (InputConfirmation.SINGLE).


func _process(delta: float) -> void:
	if not listening:
		return
	_left -= delta
	if _left <= 0.0:
		listen_button.grab_focus()  # Which ends the listening.
	else:
		input_text_edit.placeholder_text = "%s\n%d" % [_waiting_for(), ceili(_left)]


func _record_input_event(event: InputEvent) -> void:
	super(event)
	if numbered and last_input_event == event:
		input_label.text = InputHints.numbered_text(event)


## A flight stick's axis is chosen by the way it is moved, not by where it is: a lever has no
## middle to come back to, and pulled down from its top it is still on its + side.
func _process_input_event(event: InputEvent) -> void:
	var motion := event as InputEventJoypadMotion
	if not numbered or not listening:
		super(event)
	elif motion:
		get_viewport().set_input_as_handled()  # Else it moves the focus.
		var travel: float = motion.axis_value - _from.get_or_add(Vector2i(motion.device, motion.axis), motion.axis_value)
		if absf(travel) >= TRAVEL:
			var moved := motion.duplicate() as InputEventJoypadMotion
			moved.axis_value = signf(travel)
			super(moved)
	elif not axes_only:
		super(event)


func _start_listening() -> void:
	super()
	_from.clear()
	_left = LISTEN_TIME


func _stop_listening() -> void:
	super()
	input_text_edit.placeholder_text = "Not listening."


func _waiting_for() -> String:
	if axes_only:
		return "Move an axis, either way..."
	if InputEventHelper.DEVICE_JOYPAD in accept_input_devices:
		return "Press a button or move an axis..."
	return "Press a key or mouse button..."


func _on_clear_pressed() -> void:
	clear_pressed.emit()
	close()
