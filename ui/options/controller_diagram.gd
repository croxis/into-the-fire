class_name ControllerDiagram
extends Control
## A gamepad picture with a label for every control, joined by lines, showing what
## each control does. Pressing a label asks for that control to be edited.
##
## Layout is worked out in code from the data in ControllerLayouts: labels go in a
## column either side of the picture, spread evenly, ordered top to bottom by where
## their control sits so the lines cross as little as is easy.

signal control_pressed(control: Dictionary)

const LABEL_WIDTH := 300.0
const LABEL_GAP := 28.0
const PICTURE_UNITS := 64.0
const LINE_COLOR := Color(0.55, 0.75, 1.0, 0.75)
const PICTURE_TINT := Color(0.8, 0.84, 0.92, 0.9)
const UNBOUND_TINT := Color(1, 1, 1, 0.55)

var layout: Dictionary
var bindings: ControllerBindings

var _picture := TextureRect.new()
var _buttons: Array[Button] = []
## Where each line goes: [from (label edge), to (anchor on the picture)], in local pixels.
var _lines: Array[PackedVector2Array] = []


func _init() -> void:
	_picture.stretch_mode = TextureRect.STRETCH_SCALE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.modulate = PICTURE_TINT
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)
	resized.connect(_place)


func show_layout(new_layout: Dictionary, new_bindings: ControllerBindings) -> void:
	layout = new_layout
	bindings = new_bindings
	_picture.texture = load(layout.picture) as Texture2D
	_rebuild_labels()


## Re-reads the InputMap into the labels, after a binding changed.
func refresh() -> void:
	if not layout.is_empty():
		_rebuild_labels()


func _rebuild_labels() -> void:
	# The label in focus keeps it: a controller has no other way to one.
	var focused := _buttons.find_custom(func(button: Button) -> bool: return button.has_focus())
	for button in _buttons:
		button.queue_free()
	_buttons.clear()
	for control: Dictionary in layout.controls:
		var button := Button.new()
		button.text = _label_text(control)
		button.alignment = HORIZONTAL_ALIGNMENT_RIGHT if control.side == ControllerLayouts.LEFT \
				else HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.x = LABEL_WIDTH
		button.clip_text = true
		button.tooltip_text = "Press to change what %s does" % control.name
		if bindings.summary(control).is_empty():
			button.modulate = UNBOUND_TINT
		button.pressed.connect(control_pressed.emit.bind(control))
		add_child(button)
		_buttons.append(button)
	if focused != -1 and focused < _buttons.size():
		_buttons[focused].grab_focus()
	_place.call_deferred()


func _label_text(control: Dictionary) -> String:
	var text: String = control.name
	var lines := bindings.summary(control)
	if lines.is_empty():
		return text + "\n  -"
	for line: Dictionary in lines:
		var names := PackedStringArray()
		for action: StringName in line.actions:
			names.append(ControllerBindings.action_title(action))
		var prefix := "" if String(line.label).is_empty() else "%s: " % line.label
		text += "\n  %s%s" % [prefix, ", ".join(names)]
	return text


func _place() -> void:
	if layout.is_empty() or _buttons.is_empty():
		return
	var side := clampf(minf(size.y, size.x - 2.0 * (LABEL_WIDTH + LABEL_GAP)), 160.0, 900.0)
	var picture_rect := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
	_picture.position = picture_rect.position
	_picture.size = picture_rect.size
	var scale_px := side / PICTURE_UNITS
	_lines.clear()
	for column_side in [ControllerLayouts.LEFT, ControllerLayouts.RIGHT]:
		var column: Array[int] = []
		for i in layout.controls.size():
			if layout.controls[i].side == column_side:
				column.append(i)
		column.sort_custom(func(a: int, b: int) -> bool:
				return layout.controls[a].anchor.y < layout.controls[b].anchor.y)
		var slot_height := size.y / maxf(column.size(), 1)
		for row in column.size():
			var control: Dictionary = layout.controls[column[row]]
			var button := _buttons[column[row]]
			var label_size := button.get_combined_minimum_size()
			label_size.x = LABEL_WIDTH
			var y := slot_height * (row + 0.5) - label_size.y * 0.5
			var x := picture_rect.position.x - LABEL_GAP - LABEL_WIDTH if column_side == ControllerLayouts.LEFT \
					else picture_rect.end.x + LABEL_GAP
			button.position = Vector2(x, clampf(y, 0.0, maxf(size.y - label_size.y, 0.0)))
			button.size = label_size
			var edge_x := button.position.x + (LABEL_WIDTH if column_side == ControllerLayouts.LEFT else 0.0)
			_lines.append(PackedVector2Array([
				Vector2(edge_x, button.position.y + label_size.y * 0.5),
				picture_rect.position + control.anchor * scale_px,
			]))
	queue_redraw()


func _draw() -> void:
	for line in _lines:
		draw_line(line[0], line[1], LINE_COLOR, 1.5, true)
		draw_circle(line[1], 4.0, LINE_COLOR)
