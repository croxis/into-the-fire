class_name DockingGuide
extends Control
## Client: how to line a capital ship up with the CapitalDock it is cleared for
## (owner, 2026-12-21), on the helm's HUD. A round scope seen along the ship's
## own axes: the dot is the line straight out of the dock (slide the ship
## towards it), the diamond the way to point (turn towards it), and the ring is
## what the dock allows for both. Below it the same in numbers, with the
## distance and the speed. Green: the dock takes it so; amber: not yet.
##
## The limits are the server's own (DockingPolicy.refusal); this only shows them.

const GOOD := Color.GREEN
const BAD := Color(1.0, 0.75, 0.2)
const FACE := Color(1, 1, 1, 0.35)
## The scope, and the ring in it where a mark is just within the limit, in pixels.
const SCOPE := 80.0
const RING := 32.0
const FONT_SIZE := 15
const LINE_HEIGHT := 20.0

var _now := {}  # What readings() last gave; empty: nothing to show.


## Shows the way in for [param ship], or nothing when it isn't cleared for a dock.
func show_ship(ship: Ship) -> void:
	var dock := cleared_dock(ship)
	visible = dock != null
	_now = readings(ship, dock) if dock else {}
	queue_redraw()


## The dock [param ship] is cleared for, or null: not cleared, held there
## already, cleared for a small craft's bay, or a station this client doesn't know.
static func cleared_dock(ship: Ship) -> CapitalDock:
	if ship == null or ship.docking == null or ship.is_docked() \
			or ship.comms.dock_status.get("state", "") != "cleared":
		return null
	var station := DockStatusLabel.find_carrier(Galaxy.find_for(ship), ship.comms.dock_status)
	return station.get_node_or_null(NodePath(ship.comms.dock_status.get("bay", ""))) as CapitalDock if station else null


## Where [param ship] is on its way into [param dock]:
## slide: metres to go to be on its line, x right and y up as the ship sees it;
## turn: degrees to turn to point into it, x right and y up;
## aside, angle: how far off in all, as the server measures them;
## distance: metres from port to port along the line (negative: past it);
## speed: relative to the station; and on_line, straight, slow: within limits.
static func readings(ship: Ship, dock: CapitalDock) -> Dictionary:
	var port := ship.docking.global_transform.orthonormalized()
	var at := dock.global_transform.orthonormalized()
	var from_dock := at.affine_inverse() * port.origin
	var slide := port.basis.inverse() * (at.basis * Vector3(-from_dock.x, -from_dock.y, 0.0))
	var ahead := port.basis.inverse() * -dock.out()
	var station := dock.station()
	var speed := (ship.snapshots.velocity() - station.motion_velocity()).length()
	var aside := ship.docking.aside_of(dock)
	var angle := ship.docking.angle_to(dock)
	return {
		"slide": Vector2(slide.x, slide.y),
		"turn": Vector2(rad_to_deg(atan2(ahead.x, -ahead.z)),
				rad_to_deg(atan2(ahead.y, Vector2(ahead.x, ahead.z).length()))),
		"aside": aside, "angle": angle, "distance": -from_dock.z, "speed": speed,
		"on_line": aside <= CapitalDocking.MAX_ASIDE,
		"straight": angle <= CapitalDocking.MAX_ANGLE_DEG,
		"slow": speed <= station.max_docking_speed,
	}


## The numbers in words: [text, within limits] for each line.
static func lines(r: Dictionary) -> Array[Array]:
	return [
		["Slide  " + _way(r.slide, " m"), r.on_line],
		["Turn  " + _way(r.turn, "°"), r.straight],
		["Distance  %d m" % roundi(r.distance) if r.distance >= 0.0 else "Past the dock", r.distance >= 0.0],
		["Speed  %d m/s" % roundi(r.speed), r.slow],
	]


## [param by] as "12 m right, 3 m up"; "none" when both round to nothing.
static func _way(by: Vector2, unit: String) -> String:
	var parts := PackedStringArray()
	if roundi(by.x) != 0:
		parts.append("%d%s %s" % [absi(roundi(by.x)), unit, "right" if by.x > 0.0 else "left"])
	if roundi(by.y) != 0:
		parts.append("%d%s %s" % [absi(roundi(by.y)), unit, "up" if by.y > 0.0 else "down"])
	return ", ".join(parts) if not parts.is_empty() else "none"


## Where a mark goes from the scope's middle, in pixels: [param by] with its
## [param limit] on the ring, held at the edge when further off. Up is up.
static func mark_at(by: Vector2, limit: float) -> Vector2:
	return (Vector2(by.x, -by.y) / limit * RING).limit_length(SCOPE)


func _draw() -> void:
	if _now.is_empty():
		return
	var middle := Vector2(size.x - SCOPE, SCOPE)
	draw_arc(middle, SCOPE, 0.0, TAU, 48, FACE, 1.0, true)
	draw_line(middle - Vector2(SCOPE, 0), middle + Vector2(SCOPE, 0), FACE, 1.0)
	draw_line(middle - Vector2(0, SCOPE), middle + Vector2(0, SCOPE), FACE, 1.0)
	draw_arc(middle, RING, 0.0, TAU, 32, GOOD if _now.on_line and _now.straight else BAD, 2.0, true)
	draw_circle(middle + mark_at(_now.slide, CapitalDocking.MAX_ASIDE), 6.0, _color(_now.on_line))
	# A diamond, so shape and not colour tells the two marks apart.
	var turn := middle + mark_at(_now.turn, CapitalDocking.MAX_ANGLE_DEG)
	draw_polyline(PackedVector2Array([turn + Vector2(0, -10), turn + Vector2(10, 0), turn + Vector2(0, 10),
			turn + Vector2(-10, 0), turn + Vector2(0, -10)]), _color(_now.straight), 2.0, true)
	var font := get_theme_default_font()
	var y := SCOPE * 2.0 + LINE_HEIGHT
	for line in lines(_now):
		draw_string(font, Vector2(0, y), line[0], HORIZONTAL_ALIGNMENT_RIGHT, size.x, FONT_SIZE, _color(line[1]))
		y += LINE_HEIGHT


static func _color(good: bool) -> Color:
	return GOOD if good else BAD
