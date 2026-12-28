extends ConfirmationDialog
## Asked when an input the player chose is already in use for another action (#95). Both
## pages of the key bindings screen use it. Three answers: REPLACE (the new action takes the
## input, the others lose it), SHARE (all keep it) or CANCEL, which is chosen as it opens.
##
## The key, button or axis that opened it may still be held, and also move or press what is
## in here: it does nothing until let go, and nothing but the mouse does for a moment.

signal answered(choice: Choice)

enum Choice { REPLACE, SHARE, CANCEL }

const SHARE_ACTION := &"share"
const GRACE := 0.25
const InputBindings := preload("res://ui/options/input_bindings.gd")

var _input_used: InputEvent
var _held := false
var _open_for := 0.0


## Hears the dialog's input before its buttons do.
class Guard extends Node:
	func _input(event: InputEvent) -> void:
		if get_parent().ignores(event):
			get_viewport().set_input_as_handled()


func _init() -> void:
	ok_button_text = "Replace"
	add_button("Use for both", false, SHARE_ACTION)
	title = "Already in use"
	add_child(Guard.new())


func _ready() -> void:
	confirmed.connect(_answer.bind(Choice.REPLACE))
	canceled.connect(_answer.bind(Choice.CANCEL))
	custom_action.connect(_on_custom_action)


## Shows the question for [param input_text], which [param holders] (readable action names)
## already use and [param target] would get. [param event] is the press that chose it, if any.
func ask(input_text: String, holders: Array, target: String, event: InputEvent = null) -> void:
	var who := " and ".join(holders) if holders.size() < 3 \
			else "%s and %s" % [", ".join(holders.slice(0, -1)), holders[-1]]
	dialog_text = "%s is already used by %s.\n\nReplace: only %s uses it.\nUse for both: %s uses it too." % [
			input_text, who, target, target]
	_input_used = event
	_held = event != null and _is_down(event)
	_open_for = 0.0
	popup_centered()
	get_cancel_button().grab_focus.call_deferred()


## Whether [param event] is still the press that opened this, or too soon to be an answer.
func ignores(event: InputEvent) -> bool:
	if event is InputEventMouse:
		return false
	return _open_for < GRACE or (_held and _is_same_control(event))


func _process(delta: float) -> void:
	if not visible:
		return
	_open_for += delta
	_held = _held and _is_down(_input_used)


func _is_same_control(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion and _input_used is InputEventJoypadMotion:
		return event.axis == _input_used.axis and event.device == _input_used.device
	return InputBindings.same_input(event, _input_used)


static func _is_down(event: InputEvent) -> bool:
	if event is InputEventKey:
		return Input.is_physical_key_pressed(event.physical_keycode) or Input.is_key_pressed(event.keycode)
	if event is InputEventJoypadButton:
		return Input.is_joy_button_pressed(event.device, event.button_index)
	if event is InputEventJoypadMotion:
		return absf(Input.get_joy_axis(event.device, event.axis)) > 0.5
	return false


func _on_custom_action(action: StringName) -> void:
	if action == SHARE_ACTION:
		hide()
		_answer(Choice.SHARE)


func _answer(choice: Choice) -> void:
	answered.emit(choice)
