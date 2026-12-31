class_name CourseMarker
extends Control
## Client: for whoever flies a ship in hyperspace with a course set (StarMapScreen), a hexagon round the
## next beacon to fly to, with its name and how many beacons are left (#109; owner, 2026-12-31). Off
## screen, an arrow at the edge. Guidance only: nothing flies the ship.
## Nothing at all while the ship receives no beam and is in no beacon's halo (NavCharts.waypoint).
## Part of a targeting HUD (HudLayer.targeting). BeamRings draws the ring on the way there in COLOR too.

const COLOR := Color(0.4, 0.9, 1.0, 0.95)
## Outside the beacon's own bracket and the frame of a selected one.
const RADIUS := 36.0
const FONT_SIZE := 14
## Seconds between looks for the way; the mark itself moves every frame.
const INTERVAL := 0.1

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy
var _next := {}
var _since := INTERVAL


func _init() -> void:
	name = "CourseMarker"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since >= INTERVAL:
		_since = 0.0
		_next = mark_for(_galaxy, _galaxy.zones.player_character(LocalGameManager.player_id)) if _galaxy else {}
	queue_redraw()


## What to mark for [param me]: NavCharts.waypoint and `text`, or {} for nothing.
static func mark_for(galaxy: Galaxy, me: Character) -> Dictionary:
	var ship := BeamCue.ship_for(me)
	if ship == null:
		return {}
	var out := galaxy.charts.waypoint(ship, galaxy.charts.course)
	if not out.is_empty():
		out.text = text_for(galaxy.charts, out.route)
	return out


## "Next: Sol, 1 more to Proxima", or "Course: Proxima" for the last one. [param route]: from the next
## beacon to the last.
static func text_for(charts: NavCharts, route: PackedInt64Array) -> String:
	var last := charts.title_of(route[-1])
	if route.size() == 1:
		return "Course: %s" % last
	return "Next: %s, %d more to %s" % [charts.title_of(route[0]), route.size() - 1, last]


func _draw() -> void:
	if _next.is_empty() or not surface.begin(self, _galaxy):
		return
	var mark := surface.mark(_next.place)
	draw_set_transform_matrix(mark.frame)
	if not mark.on_screen:
		draw_colored_polygon(ContactBrackets.arrow_points(Vector2.ZERO, mark.angle), COLOR)
		draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 6, COLOR, 2.0)
		return
	var corners := PackedVector2Array()
	for i in 7:
		corners.append(Vector2.from_angle(TAU * i / 6.0) * RADIUS)
	draw_polyline(corners, COLOR, 2.0, true)
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(_next.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	draw_string(font, Vector2(-width / 2.0, -RADIUS - 6.0), _next.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, COLOR)
