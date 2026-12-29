class_name PasswordReveal
extends Button
## The eye beside a menu's password field: the field is masked until the eye is
## pressed, and masked again when its page is hidden. The field takes the
## engine's font and the eye is drawn, as the menu font lacks most symbols.

const SIZE := Vector2(72, 0)  # As tall as its row.

var _field: LineEdit


## Masks [param field] and puts an eye after it, the two in a row where the
## field was. The field's node path gains that row: keep a reference to it.
static func attach(field: LineEdit) -> PasswordReveal:
	var row := HBoxContainer.new()
	row.name = String(field.name) + "Row"
	var parent := field.get_parent()
	var index := field.get_index()
	parent.add_child(row)
	parent.move_child(row, index)
	field.reparent(row)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.secret = true
	# The menu font has no mask character, and can't tell a password apart.
	field.add_theme_font_override(&"font", ThemeDB.fallback_font)
	var eye := PasswordReveal.new()
	eye._field = field
	row.add_child(eye)
	return eye


func _init() -> void:
	toggle_mode = true
	custom_minimum_size = SIZE
	tooltip_text = "Show password"
	accessibility_name = "Show password"
	toggled.connect(_on_toggled)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		button_pressed = false


func _on_toggled(shown: bool) -> void:
	_field.secret = not shown
	tooltip_text = "Hide password" if shown else "Show password"
	accessibility_name = tooltip_text
	queue_redraw()


## An eye; struck through while the password shows (press to hide it).
func _draw() -> void:
	var colour := get_theme_color(&"font_color")
	var centre := size / 2.0
	var half := Vector2(minf(size.x * 0.34, 26.0), minf(size.y * 0.22, 14.0))
	for side: float in [-1.0, 1.0]:
		var lid := PackedVector2Array()
		for i in 17:
			var t := i / 16.0
			lid.append(centre + Vector2(lerpf(-half.x, half.x, t), side * sin(t * PI) * half.y))
		draw_polyline(lid, colour, 3.0, true)
	draw_circle(centre, half.y * 0.45, colour)
	if button_pressed:
		draw_line(centre + Vector2(-half.x, half.y), centre + Vector2(half.x, -half.y), colour, 3.0, true)
