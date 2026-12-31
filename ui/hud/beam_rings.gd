class_name BeamRings
extends Control
## Client: for whoever flies a ship inside a nav beacon's halo in hyperspace, a purple ring for each
## beam that starts there (owner, 2026-12-28): where the beam leaves the halo, across it, RADIUS wide
## each way, with the name of where it goes. Lined up like a gun sight: a ship on the beam sees the far
## beacon inside its ring; off it, the ring stands to the side the beam is on, and the ship has to
## move that way (the ring is nearer than the beacon). So a pilot can get onto the beam, and stay there, before
## leaving the halo, where a beam is soon only 3 km wide (TachyonBeams).
## The server says which beacons are joined (BeamSense.relays): beams themselves are never sent. It
## knows both ends by then: in a halo a ship detects the beacons joined to it.
## The ring on the player's course (NavCharts.waypoint) is thicker, in CourseMarker's colour.
## Part of a targeting HUD (HudLayer.targeting).

## Half a ring's width, metres.
const RADIUS := 500.0
## Points around the ring (each one costs a ray on a cockpit's glass).
const POINTS := 32
const COLOR := BeamCue.ARROW
const FONT_SIZE := 14

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "BeamRings"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _galaxy == null:
		return
	var own := BeamCue.ship_for(_galaxy.zones.player_character(LocalGameManager.player_id))
	if own == null or own.beam.relays.is_empty() or not surface.begin(self, _galaxy):
		return
	var next: int = _galaxy.charts.waypoint(own, _galaxy.charts.course).get("id", 0)
	for ring in rings_for(own):
		var color := CourseMarker.COLOR if ring.id == next else COLOR
		_draw_ring(ring.frame, color)
		var under := surface.mark((ring.frame as Transform3D).origin)
		if under.on_screen:
			_draw_name(under.frame, ring.frame, _galaxy.charts.title_of(ring.id), color)


## The rings for [param own]: {frame: its middle, facing along the beam, id: the beacon it leads to}.
static func rings_for(own: Ship) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var system := own.get_current_system()
	if system == null:
		return out
	var by_id := {}
	for object in system.get_objects():
		if object.tachyon_halo_m > 0.0 and not object.is_queued_for_deletion():
			by_id[object.ship_id] = object
	var relays := own.beam.relays
	for i in range(0, relays.size() - 1, 2):
		var here: SpaceObject = by_id.get(relays[i])
		var there: SpaceObject = by_id.get(relays[i + 1])
		if here == null or there == null:
			continue  # Not on this client yet.
		var way := here.global_position.direction_to(there.global_position)
		var up := Vector3.UP if absf(way.y) < 0.99 else Vector3.BACK
		out.append({"frame": Transform3D(Basis.looking_at(way, up), here.global_position + way * here.tachyon_halo_m),
				"id": there.ship_id})
	return out


func _draw_ring(frame: Transform3D, color: Color) -> void:
	draw_set_transform_matrix(Transform2D())
	var last := {}
	for i in POINTS + 1:
		var angle := TAU * i / POINTS
		var mark := surface.mark(frame * (Vector3(cos(angle), sin(angle), 0.0) * RADIUS))
		if mark.on_screen and not last.is_empty() and last.on_screen:
			draw_line(last.frame.origin, mark.frame.origin, color, 2.0 if color == COLOR else 4.0, true)
		last = mark


## [param title] just outside the ring, above it: the beacon's own label is beside its bracket.
func _draw_name(middle: Transform2D, frame: Transform3D, title: String, color: Color) -> void:
	var edge := surface.mark(frame * Vector3(RADIUS, 0.0, 0.0))
	var out := middle.origin.distance_to(edge.frame.origin) / maxf(middle.get_scale().x, 0.001) if edge.on_screen else 0.0
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	draw_set_transform_matrix(middle)
	draw_string(font, Vector2(-width / 2.0, -out - 8.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
