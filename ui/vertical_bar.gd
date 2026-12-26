@tool
extends Control

# https://www.reddit.com/r/godot/comments/kdimah/ui_create_altimeter_right_bar_and_airspeed/

@onready var font:Font = Control.new().get_theme_font('font')
var current_velocity:int = 0:
	set(velocity):
		if velocity == current_velocity:
			return
		current_velocity = velocity
		#trigger redraw
		queue_redraw()
@export var displayAbove = 300
@export var displayBelow = 300
@export var displayStepText  = 100
@export var displayStepSmallLines = 20
@export var display_color: Color = Color.GREEN
@export var right_justify: bool = false
@export var draw_outline: bool = true
@export var font_size := 10
@export var big_line_length := 12.0
@export var little_line_length := 4.0
## Size of the text and tick lines; the bar itself keeps its size.
@export var display_scale := 1.0
## Which way the text's down goes, and how far: (0, 1) is plain text. On a
## leaning pane of glass, what makes it look upright and full height from the seat.
@export var text_down := Vector2.DOWN


## The speeds that get a line, in the order they are drawn, and how far along the
## bar each is. Steps only through multiples of the two steps, not every speed.
func marks() -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}
	var each: float = size.y / (displayAbove + displayBelow)
	var top: int = current_velocity + displayAbove
	var bottom: int = current_velocity - displayBelow
	var step := _common_step(displayStepText, displayStepSmallLines)
	for velocity in range(top - posmod(top, step), bottom, -step):
		if velocity % displayStepText == 0 or velocity % displayStepSmallLines == 0:
			out[velocity] = (top - velocity + 1) * each
	return out


## The largest step that lands on every multiple of both.
static func _common_step(a: int, b: int) -> int:
	while b != 0:
		var rest := a % b
		a = b
		b = rest
	return absi(a)


func _draw():
	var localRect = Rect2(Vector2(0, 0), size)
	if draw_outline:
		draw_rect(localRect, Color.GREEN, false, 2.0)
	
	var lineHeight = font.get_height(font_size) * display_scale * text_down.y
	var cursorPosition = Vector2(localRect.position.x, 0)
	if right_justify:
		cursorPosition.x = localRect.end.x
	
	if not right_justify:
		_text(Vector2(localRect.position.x + 50, size.y/2 + lineHeight/4), "< " + str(current_velocity) + " m/s")
	else:
		# Ends beside the numbers, however long it is.
		var readout := str(current_velocity) + " m/s >"
		var width := font.get_string_size(readout, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * display_scale
		_text(Vector2(localRect.end.x - 50 - width, size.y/2 + lineHeight/4), readout)
	
	
	var places := marks()
	for velocity in places:
		
		cursorPosition.y = places[velocity]
		
		if not right_justify:
			if velocity % displayStepText == 0:
				#altitude Number
				_text(Vector2(cursorPosition.x + 20, cursorPosition.y + lineHeight/4), str(velocity))
				
				#altitude Line
				var linePositionStart = Vector2(cursorPosition.x, cursorPosition.y)
				var linePositionEnd = Vector2(linePositionStart.x + big_line_length * display_scale, linePositionStart.y)
				draw_line(linePositionStart, linePositionEnd, display_color, display_scale, true)
			
			elif velocity % displayStepSmallLines == 0:
			#small lines inbetween
				var linePositionStart = Vector2(cursorPosition.x, cursorPosition.y)
				var linePositionEnd = Vector2(linePositionStart.x + little_line_length * display_scale, linePositionStart.y)
				
				draw_line(linePositionStart, linePositionEnd, display_color, display_scale, true)  
		else:
			if velocity % displayStepText == 0:
				#altitude Number
				_text(Vector2(cursorPosition.x - 45, cursorPosition.y + lineHeight/4), str(velocity))
				
				#altitude Line
				var linePositionStart = Vector2(localRect.end.x, cursorPosition.y)
				var linePositionEnd = Vector2(linePositionStart.x - big_line_length * display_scale, linePositionStart.y)
				draw_line(linePositionStart, linePositionEnd, display_color, display_scale, true)
			
			elif velocity % displayStepSmallLines == 0:
			#small lines inbetween
			
				var linePositionStart = Vector2(localRect.end.x, cursorPosition.y )
				var linePositionEnd = Vector2(linePositionStart.x - little_line_length * display_scale, linePositionStart.y)
				
				draw_line(linePositionStart, linePositionEnd, display_color, display_scale, true)


## Text at [param at], scaled (font sizes are whole numbers, so 75% of 10 isn't one).
func _text(at: Vector2, text: String) -> void:
	draw_set_transform_matrix(Transform2D(Vector2.RIGHT * display_scale, text_down * display_scale, at))
	draw_string(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, display_color)
	draw_set_transform(Vector2.ZERO)
