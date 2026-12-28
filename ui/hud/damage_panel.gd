class_name DamagePanel
extends Control
## Client: the damaged systems of the ship the local player flies, worst first, at
## the bottom, left of the middle; hidden while nothing is damaged (#91). Each has its name
## (ShipPart), a bar and how much of it works, or LOST: words and the bar's
## length say it, the colour only repeats it. Steady, never flashing.
##
## Reads the ship's own SystemHealths, which every machine has: a client's are kept
## by SpaceObject.system_points, so it needs nothing sent for it.
## DamageNotice says when something is newly hit.

const INTERVAL := 0.1
## Longer lists end with how many more there are: a cruiser has dozens of systems.
const MAX_ROWS := 6
const WIDTH := 410.0
const ROW := 25.0
const PADDING := 8.0
const MARGIN := 16.0  # From the window's bottom.
## From its left: right of the console list, which fills a cruiser's left edge, and left of the sideways speed.
const LEFT := 376.0
const BAR := Vector2(64.0, 12.0)
const STATE_WIDTH := 56.0  # Room for "LOST" right of the bar.
const FONT_SIZE := 18
const NAME_WIDTH := WIDTH - PADDING * 3.0 - STATE_WIDTH - BAR.x  # Left of the bar.
const BACKGROUND := Color(0.0, 0.0, 0.0, 0.7)
const TITLE_COLOR := Color(1, 1, 1, 0.7)
const DAMAGED := Color(1.0, 0.8, 0.35)
const LOST := Color(1.0, 0.45, 0.4)

var _galaxy: Galaxy
var _since := 0.0
var _ship_id := 0  # Instance ID of the ship _parts are of.
var _parts: Array[ShipPart] = []
var _rows: Array[ShipPart] = []  # The damaged ones, worst first.
var _drawn := PackedStringArray()


func _init() -> void:
	name = "DamagePanel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = LEFT
	offset_right = LEFT + WIDTH
	offset_bottom = -MARGIN
	offset_top = -MARGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	update()


## Looks at the ship the player flies now.
func update() -> void:
	var ship := ForwardMarker.flown_by(_galaxy.zones.player_character(LocalGameManager.player_id))
	var id := ship.get_instance_id() if ship else 0
	if id != _ship_id:
		_ship_id = id
		_parts.clear()
		if ship:
			_parts = ShipPart.all_of(ship)
	_rows = _parts.filter(func(part: ShipPart) -> bool: return part.efficiency() < 1.0)
	# Same health, same order every time: by name, so rows don't swap places.
	_rows.sort_custom(func(a: ShipPart, b: ShipPart) -> bool:
			return a.name < b.name if is_equal_approx(a.efficiency(), b.efficiency()) \
					else a.efficiency() < b.efficiency())
	visible = not _rows.is_empty()
	var now := lines()
	if now == _drawn:
		return
	_drawn = now
	offset_top = offset_bottom - PADDING * 2.0 - ROW * (now.size() + 1)
	queue_redraw()


## What it says, a line each, without the title.
func lines() -> PackedStringArray:
	var out := PackedStringArray()
	for part in _rows.slice(0, MAX_ROWS):
		out.append("%s %s" % [part.name, state_text(part)])
	if _rows.size() > MAX_ROWS:
		out.append("and %d more" % (_rows.size() - MAX_ROWS))
	return out


## "60%", or "LOST". A damaged part is never "100%", nor a working one "0%".
static func state_text(part: ShipPart) -> String:
	return "LOST" if part.is_lost() else "%d%%" % clampi(roundi(part.efficiency() * 100.0), 1, 99)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var font := get_theme_default_font()
	var baseline := PADDING + ROW * 0.75
	_text(font, "DAMAGE", PADDING, baseline, TITLE_COLOR)
	for part in _rows.slice(0, MAX_ROWS):
		baseline += ROW
		var color := LOST if part.is_lost() else DAMAGED
		_text(font, part.name, PADDING, baseline, color)
		var bar := Rect2(Vector2(size.x - PADDING - STATE_WIDTH - BAR.x, baseline - BAR.y - 1.0), BAR)
		draw_rect(bar, color, false, 1.0)
		draw_rect(Rect2(bar.position, Vector2(BAR.x * part.efficiency(), BAR.y)), color)
		_text(font, state_text(part), PADDING, baseline, color, HORIZONTAL_ALIGNMENT_RIGHT)
	if _rows.size() > MAX_ROWS:
		_text(font, _drawn[-1], PADDING, baseline + ROW, TITLE_COLOR)


func _text(font: Font, text: String, x: float, y: float, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font, Vector2(x, y), text, align, size.x - PADDING * 2.0, FONT_SIZE, color)
