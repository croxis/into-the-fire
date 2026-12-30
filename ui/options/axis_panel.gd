extends VBoxContainer
## A controller's axes and how each answers (AxisTuning): a row for every axis, with a bar
## that shows where it is and what it gives now. An axis without an action is listed once it
## has been moved, as Godot doesn't say how many a stick has.

const InputBindings := preload("res://ui/options/input_bindings.gd")
const AxisTuning := preload("res://ui/options/axis_tuning.gd")

const _SLIDERS := {
	"deadzone": [0.0, 0.5, 0.01, "Travel around zero that gives nothing. Raise it if the ship drifts with the stick let go."],
	"curve": [1.0, 3.0, 0.1, "1 is even all the way. Higher is finer near zero and steeper near full."],
	"full_at": [0.5, 1.0, 0.01, "How far to push for full. Lower it if the stick doesn't reach full at its end."],
}
const _HEADERS := ["Axis", "Now", "Deadzone", "Curve", "Full at", "Direction", "Zero at"]
const _GAMEPAD_AXES := ["Left stick left / right", "Left stick up / down", "Right stick left / right",
		"Right stick up / down", "Left trigger", "Right trigger"]
const INVERT_TIP := "Swaps the axis's two directions."
const _ZERO_TIP := "Middle: two directions, such as forward and reverse. An end: a lever with one,\nthat works the action on its other end."

var _device := -1
var _joy_name := ""
var _rows: Array[Dictionary] = []


func _init() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = _HEADERS.size()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	for header: String in _HEADERS:
		grid.add_child(_label(header))
	for axis in JOY_AXIS_MAX:
		_rows.append(_make_row(grid, axis))
	var reset_button := Button.new()
	reset_button.text = "Reset axis settings"
	reset_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reset_button.pressed.connect(reset_axes)
	add_child(reset_button)


func show_device(device: int, joy_name: String) -> void:
	_device = device
	_joy_name = joy_name
	_refresh()


func reset_axes() -> void:
	AxisTuning.reset(_joy_name)
	_refresh()


func _make_row(grid: GridContainer, axis: int) -> Dictionary:
	var row := {"name": _label(""), "bar": Bar.new(), "sliders": {}}
	row.name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(row.name)
	grid.add_child(row.bar)
	row.cells = [row.name, row.bar]
	for setting: String in _SLIDERS:
		var range_: Array = _SLIDERS[setting]
		var box := HBoxContainer.new()
		var slider := HSlider.new()
		slider.name = "%s%d" % [setting, axis]
		slider.min_value = range_[0]
		slider.max_value = range_[1]
		slider.step = range_[2]
		slider.scrollable = false  # The wheel is for the list.
		slider.custom_minimum_size.x = 100
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.tooltip_text = range_[3]
		var number := _label("")
		number.custom_minimum_size.x = 48
		slider.value_changed.connect(func(value: float) -> void:
				number.text = _number(setting, value)
				_change(axis, setting, value))
		box.add_child(slider)
		box.add_child(number)
		grid.add_child(box)
		row.cells.append(box)
		row.sliders[setting] = [slider, number]
	row.invert = Button.new()  # A check box hardly shows on this screen's dark background.
	row.invert.toggle_mode = true
	row.invert.name = "Invert%d" % axis
	row.invert.tooltip_text = INVERT_TIP
	row.invert.toggled.connect(func(on: bool) -> void:
			row.invert.text = invert_text(on)
			_change(axis, "invert", on))
	row.zero = OptionButton.new()
	for text: String in ["Middle", "- end", "+ end"]:  # AxisTuning.Zero's order.
		row.zero.add_item(text)
	row.zero.tooltip_text = _ZERO_TIP
	row.zero.item_selected.connect(func(index: int) -> void: _change(axis, "zero", index))
	for cell: Control in [row.invert, row.zero]:
		grid.add_child(cell)
		row.cells.append(cell)
	return row


func _change(axis: int, setting: String, value: Variant) -> void:
	AxisTuning.set_tuning(_joy_name, axis, setting, value)


func _refresh() -> void:
	for axis in _rows.size():
		var row := _rows[axis]
		var tuning := AxisTuning.tuning_of(_joy_name, axis)
		for setting: String in row.sliders:
			row.sliders[setting][0].set_value_no_signal(tuning[setting])
			row.sliders[setting][1].text = _number(setting, tuning[setting])
		row.invert.set_pressed_no_signal(tuning.invert)
		row.invert.text = invert_text(tuning.invert)
		row.invert.disabled = AxisTuning.is_trigger(_joy_name, axis)
		row.zero.select(tuning.zero)
		row.zero.disabled = not AxisTuning.is_stick(_joy_name)  # A gamepad has no lever.
		var actions := _actions_on(axis)
		row.name.text = _axis_name(axis) + ("" if actions.is_empty() else "\n" + " / ".join(actions))
		_show_row(row, not actions.is_empty())


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or _device < 0:
		return
	for axis in _rows.size():
		var raw := Input.get_joy_axis(_device, axis)
		if raw != 0.0:
			_show_row(_rows[axis], true)
		var tuning := AxisTuning.tuning_of(_joy_name, axis)
		_rows[axis].bar.show_axis(raw, AxisTuning.shape(raw, tuning))


## What the axis does, its low side first.
func _actions_on(axis: int) -> PackedStringArray:
	var found := PackedStringArray()
	for side: float in [-1.0, 1.0]:
		for action in AppSettings.get_action_names(false):
			for event in InputMap.action_get_events(action):
				var motion := event as InputEventJoypadMotion
				if motion and motion.axis == axis and signf(motion.axis_value) == side and motion.device in [-1, _device]:
					var title := InputBindings.stick_title(action)
					if not title in found:
						found.append(title)
	return found


func _show_row(row: Dictionary, on: bool) -> void:
	for cell: Control in row.cells:
		cell.visible = on


func _axis_name(axis: int) -> String:
	if AxisTuning.is_stick(_joy_name) or axis >= _GAMEPAD_AXES.size():
		return "Axis %d" % (axis + 1)
	return _GAMEPAD_AXES[axis]


static func invert_text(on: bool) -> String:
	return "Inverted" if on else "Normal"


static func _number(setting: String, value: float) -> String:
	return "%.1f" % value if setting == "curve" else "%d%%" % roundi(value * 100.0)


static func _label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


## The axis's place as a line, and what it gives as a bar from the middle.
class Bar extends Control:
	var _raw := 0.0
	var _out := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(160, 20)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func show_axis(raw: float, out: float) -> void:
		if raw != _raw or out != _out:
			_raw = raw
			_out = out
			queue_redraw()

	func _draw() -> void:
		var middle := size.x / 2.0
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.1))
		draw_rect(Rect2(middle, 0, _out * middle, size.y).abs(), Color(0.55, 0.75, 1.0, 0.75))
		draw_line(Vector2(middle, 0), Vector2(middle, size.y), Color(1, 1, 1, 0.4))
		var at := middle * (1.0 + _raw)
		draw_line(Vector2(at, 0), Vector2(at, size.y), Color.WHITE, 2.0)
