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
@export var draw_outline: bool = true
@export var font_size := 10
@export var big_line_length := 12.0
@export var little_line_length := 4.0
## Size of the text and tick lines; the bar itself keeps its size.
@export var display_scale := 1.0

	
## The speeds that get a line, in the order they are drawn, and how far along the
## bar each is. Steps only through multiples of the two steps, not every speed.
func marks() -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}
	var each: float = size.x / (displayAbove + displayBelow)
	var first: int = current_velocity - displayBelow
	var end: int = current_velocity + displayAbove
	var step := _common_step(displayStepText, displayStepSmallLines)
	for velocity in range(first + posmod(-first, step), end, step):
		if velocity % displayStepText == 0 or velocity % displayStepSmallLines == 0:
			out[velocity] = (velocity - first + 1) * each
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
	
	#outline	
	var lineHeight = font.get_height() * display_scale
	var cursorPosition = Vector2(localRect.position.x, 0)
	
	# Stupid unicode arrow isn't centered oin text. Hand drawing
	#var points = PoolVector2Array()
	#points.push_back(Vector2(localRect.position.x + 59, self.rect_size.y/2 + lineHeight/2))
	#points.push_back(Vector2(localRect.position.x + 64, self.rect_size.y/2 + lineHeight))
	#points.push_back(Vector2(localRect.position.x + 64, self.rect_size.y/2 + lineHeight/4))
	#var colors = PoolColorArray([display_color])
	#draw_polygon(points, colors)
	
	var label_size = font.get_string_size(str( current_velocity) + " m/s") * display_scale
	
	_text(Vector2(self.size.x/2 - label_size.x/2, 34 + lineHeight),  str(current_velocity) + " m/s")
	
	var places := marks()
	for velocity in places:
		cursorPosition.x = places[velocity]
		
		if velocity % displayStepText == 0:
			#altitude Number
			#
			var string_size = font.get_string_size(str(velocity)) * display_scale
			_text(Vector2(cursorPosition.x - string_size.x / 2, cursorPosition.y + 26), str(velocity))
			
			#altitude Line
			var linePositionStart = Vector2(cursorPosition.x, cursorPosition.y)
			var linePositionEnd  =  Vector2(linePositionStart.x, linePositionStart.y + big_line_length * display_scale)
			draw_line(linePositionStart,linePositionEnd, display_color, display_scale, true)
		
		elif velocity % displayStepSmallLines == 0:
			#small lines inbetween
			var linePositionStart = Vector2(cursorPosition.x, cursorPosition.y )
			var linePositionEnd = Vector2(linePositionStart.x, linePositionStart.y + little_line_length * display_scale)		
			draw_line(linePositionStart,linePositionEnd, display_color, display_scale, true)


## Text at [param at], scaled (font sizes are whole numbers, so 75% of 10 isn't one).
func _text(at: Vector2, text: String) -> void:
	draw_set_transform(at, 0.0, Vector2.ONE * display_scale)
	draw_string(font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, display_color)
	draw_set_transform(Vector2.ZERO)
