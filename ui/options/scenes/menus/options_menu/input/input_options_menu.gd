@tool
extends "res://addons/maaacks_options_menus/base/nodes/menus/options_menu/input/input_options_menu.gd"
## The addon's key bindings list with a Clear button, and a question when an input is in use
## where the addon refused it (#95). Bindings change by InputBindings' rules.

## The bindings changed: other pages show them too.
signal changed

const InputBindings := preload("res://ui/options/input_bindings.gd")
const Prompt := preload("res://ui/options/binding_conflict_prompt.gd")

var bindings := InputBindings.new()
var prompt := Prompt.new()

var _action := &""  # What the prompt is about: the action, its new input and its old one.
var _event: InputEvent
var _old: InputEvent


## Not the addon's _ready, which also loads the saved bindings again. That was done at the
## start (AppConfig); since then a gamepad's defaults have moved to the pads plugged in now
## (ControllerDefaults), and loading over those drops an action's other inputs.
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	remapping_mode = remapping_mode
	key_assignment_window.confirmed.connect(_on_key_assignment_window_confirmed)
	key_assignment_window.clear_pressed.connect(_on_clear_pressed)
	reset_button.pressed.connect(_on_reset_button_pressed)
	reset_confirmation.confirmed.connect(_on_reset_confirmation_confirmed)
	prompt.answered.connect(_on_answered)
	add_child(prompt)


func _open_key_assignment_window(action_name: String, readable_input_name := "", accepted_input_devices: Array = []) -> void:
	key_assignment_window.can_clear = active_menu.editing_event() != null
	key_assignment_window.last_input_event = null
	super(action_name, readable_input_name, accepted_input_devices)


func _add_action_event() -> void:
	_action = active_menu.editing_action_name
	_event = key_assignment_window.last_input_event
	_old = active_menu.editing_event()
	if _event == null or bindings.already_does(_event, _action):
		return
	var others := bindings.clashes(_event, _action)
	if others.is_empty():
		_assign(false)
		return
	# Once the window that asked for the input has closed.
	prompt.ask.call_deferred(active_menu.input_text(_event), others.map(ControllerBindings.action_title),
			ControllerBindings.action_title(_action), _event)


func _on_answered(choice: Prompt.Choice) -> void:
	if choice != Prompt.Choice.CANCEL:
		_assign(choice == Prompt.Choice.REPLACE)


func _assign(replace: bool) -> void:
	bindings.assign(_event, _action, _old, replace)
	refresh()
	changed.emit()


func _on_clear_pressed() -> void:
	bindings.clear(active_menu.editing_event(), active_menu.editing_action_name)
	refresh()
	changed.emit()


func refresh() -> void:
	active_menu.reset()


## Every device's, with what the player cleared.
func reset_inputs() -> void:
	AppSettings.reset_to_default_inputs()
	InputBindings.forget_cleared()
	ControllerDefaults.apply_now()  # project.godot has no gamepad's own set.
	refresh()
	changed.emit()
