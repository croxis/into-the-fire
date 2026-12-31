class_name ContactBrackets
extends Control
## Client: a bracket on the HUD for every other ship in the zone the player is
## viewing, with its name and, under it, its distance, visible however far away it is (a
## Starfury 10 km out is smaller than a pixel). A ship off screen gets an arrow
## at the edge pointing to it. Red for ships hostile to the player (Hostility:
## in an arena, the other wings of the player's air group, though they share the
## side), green for the rest of the player's side (the same top-level faction),
## amber for anyone else. Colour isn't enough for red/green colourblind players, so the
## mark's shape says it too: a square reticle (crosshair042) for hostile ships,
## a diamond (crosshair043) for the rest, tinted with those colours; off screen,
## a filled arrow for hostile ships and a hollow one for the rest.
##
## Only ships this client knows are drawn, so fog of war (network/) already
## decides what shows. Part of a targeting HUD (HudLayer.targeting); drawn only where something renders.

enum Side { OWN, OTHER, HOSTILE }

## How far in from the screen's edge arrows sit, in pixels.
const EDGE_MARGIN := 28.0
## Half a mark's width, in pixels.
const BRACKET := 16.0
const HOSTILE_ICON := preload("res://ui/crosshair/crosshair042.png")
const OTHER_ICON := preload("res://ui/crosshair/crosshair043.png")
## The frame round the selected target (owner, 2026-11-30), drawn larger than
## the mark: its shape, not its colour, says which ship is selected.
const TARGET_ICON := preload("res://ui/crosshair/crosshair147.png")
const TARGET_SCALE := 1.75
## The name and distance text's size, and how far the lead pip (LeadIndicator)
## must stay from it: its ring's radius plus a margin.
const LABEL_SIZE := 13
const PIP_CLEARANCE := 10.0
## Half the selected subsystem's square, in pixels.
const SUBSYSTEM_MARK := 5.0
## The cleared bay's marker (DockStatusLabel tells the rest).
const BAY_ICON := preload("res://ui/crosshair/crosshair027.png")
const BAY_COLOR := Color(0.55, 0.85, 1.0, 0.95)
## A patrol shift's next waypoint (economy slice 7b, PatrolShifts): a ring,
## unlike any ship's mark, with the shift's hits and time left.
const WAYPOINT_ICON := preload("res://ui/crosshair/crosshair031.png")
const WAYPOINT_COLOR := Color(1.0, 0.9, 0.45, 0.95)
const COLORS := {Side.OWN: Color(0.35, 1.0, 0.45, 0.9), Side.OTHER: Color(1.0, 0.75, 0.2, 0.9),
		Side.HOSTILE: Color(1.0, 0.25, 0.2, 0.95)}

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "ContactBrackets"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _galaxy == null or _galaxy.zone_view.zone == null:
		return
	if not surface.begin(self, _galaxy):
		return
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	var mine := me.faction if me else null
	var arena := (_galaxy.zone_view.zone as System).arena if _galaxy.zone_view.zone is System else false
	var font := get_theme_default_font()
	var selected := _galaxy.hud.targets.target()
	var subsystem := _galaxy.hud.targets.subsystem()
	var priority := PriorityIndicator.named_ship(own)
	var roster := _galaxy.wing_roster
	var at_edge: Array[Vector2] = []  # Where numbers of wingmen off screen stand.
	var taken: Array[Rect2] = []  # The names drawn so far, on the canvas.
	for ship in contacts_in(_galaxy.zone_view.zone, own):
		var side := side_of(ship, mine, arena, me)
		var color: Color = COLORS[side]
		var mark := surface.mark(ship.global_position)
		draw_set_transform_matrix(mark.frame)  # Its middle is the origin.
		if mark.on_screen:
			draw_texture_rect(icon_of(side), Rect2(-Vector2.ONE * BRACKET,
					Vector2.ONE * BRACKET * 2.0), false, color)
			var title := label_of(ship)
			var aim_point := Vector3.INF
			if ship == selected and subsystem:
				title += "  [%s]" % TargetSelector.subsystem_text(subsystem)
				aim_point = subsystem.aim_point()
			var text := mark_text(title, surface.eye().distance_to(ship.global_position))
			var avoid := _pip_offset(me, ship, mark, aim_point) if ship == selected or ship == priority \
					else Vector2.INF
			var reach := BRACKET * (TARGET_SCALE if ship == selected else 1.0)
			var text_at := label_origin(font, text, reach, avoid, mark.frame.origin, surface.canvas_size(), taken)
			taken.append(label_box(font, text, mark.frame.origin, text_at))
			draw_multiline_string(font, text_at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, -1, color)
			if ship == selected:
				var half := Vector2.ONE * BRACKET * TARGET_SCALE
				draw_texture_rect(TARGET_ICON, Rect2(-half, half * 2.0), false, color)
				if subsystem:
					_draw_subsystem(subsystem, color)
		else:
			_draw_arrow(Vector2.ZERO, mark.angle, color, side == Side.HOSTILE)
			if ship == selected:
				draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 24, color, 2.0)  # The selected one's arrow is ringed.
		var wing_mark := roster.mark_of(ship)
		if wing_mark:
			_draw_wing_mark(font, wing_mark, color, mark, at_edge)
	_draw_bay(own, font)
	if own and not own.is_capital and not own.is_station:
		_draw_waypoint(font)  # Out in a small craft: dead or aboard, the last shift may linger.
	draw_set_transform(Vector2.ZERO)


## One of the player's wing (WingRoster): a chevron over the mark, with the number the wing list has for its
## pilot, so its shape says it and not its colour. Off screen, the number by the arrow, on
## the screen's side of it, clear of those already there ([param at_edge]): a wing often lies one way.
func _draw_wing_mark(font: Font, text: String, color: Color, mark: Dictionary, at_edge: Array[Vector2]) -> void:
	var half := Vector2(20.0, 0.0)
	if not mark.on_screen:
		var inward := edge_offset(mark.frame.origin, -Vector2.from_angle(mark.angle), at_edge)
		at_edge.append(mark.frame.origin + inward)
		draw_string(font, inward - half + Vector2(0.0, 5.0), text, HORIZONTAL_ALIGNMENT_CENTER, half.x * 2.0,
				LABEL_SIZE + 2, color)
		return
	var tip := Vector2(0.0, -BRACKET * TARGET_SCALE - 10.0)  # Clear of the selected one's frame.
	draw_polyline(PackedVector2Array([tip + Vector2(-9.0, 8.0), tip, tip + Vector2(9.0, 8.0)]), color, 2.5, true)
	draw_string(font, tip - half - Vector2(0.0, 4.0), text, HORIZONTAL_ALIGNMENT_CENTER, half.x * 2.0,
			LABEL_SIZE + 2, color)


## How far from an arrow at [param at] its number goes, along [param way]: past the others in [param taken].
static func edge_offset(at: Vector2, way: Vector2, taken: Array[Vector2]) -> Vector2:
	var out := way * 28.0
	while taken.any(func(other: Vector2) -> bool: return other.distance_to(at + out) < 17.0):
		out += way * 6.0
	return out


## A small square on the selected subsystem [param h] (Y). Leaves the
## transform at its mark.
func _draw_subsystem(h: SystemHealth, color: Color) -> void:
	var at := surface.mark(h.aim_point())
	if not at.on_screen:
		return
	draw_set_transform_matrix(at.frame)
	draw_rect(Rect2(-Vector2.ONE * SUBSYSTEM_MARK, Vector2.ONE * SUBSYSTEM_MARK * 2.0), color, false, 1.5)


## Where [param ship]'s lead pip is (aimed at [param point] when finite, a
## subsystem), from [param mark]'s origin, when the player's guns would draw
## one there; INF otherwise.
func _pip_offset(me: Character, ship: SpaceObject, mark: Dictionary, point := Vector3.INF) -> Vector2:
	var system := LeadIndicator.armed_system(me)
	var armed := me.current_ship if system else null
	if armed == null or armed == ship or not mark.on_screen:
		return Vector2.INF
	var aim := LeadIndicator.aim_at(armed, ship, system, point)
	if aim.is_empty():
		return Vector2.INF
	var pip := surface.mark(aim.pip)
	if not pip.on_screen:
		return Vector2.INF
	return (pip.frame.origin as Vector2) - (mark.frame.origin as Vector2)


## A mark's label: [param title] (a name, a patrol's progress), and under it
## the distance, [param metres] (owner 2026-12-22: on a second line).
static func mark_text(title: String, metres: float) -> String:
	return "%s\n%s" % [title, distance_text(metres)]


## Where the name and distance text starts, from the mark's origin. It goes to
## the right of the mark, else to its left, else under it: the first that stays
## on the pane (canvas [param canvas], the mark at [param at]), clear of the
## lead pip [param avoid] (from the mark) and of the names already drawn
## ([param taken], label_box). Else the right. [param reach] is how far down
## the mark goes.
static func label_origin(font: Font, text: String, reach: float, avoid: Vector2,
		at: Vector2, canvas: Vector2, taken: Array[Rect2] = []) -> Vector2:
	var width := label_size(font, text).x
	var right := Vector2(BRACKET + 4.0, 4.0)
	var candidates := [right, Vector2(-BRACKET - 4.0 - width, 4.0),
			Vector2(-width / 2.0, reach + LABEL_SIZE + 4.0)]  # Its first line's baseline.
	for origin: Vector2 in candidates:
		var box := label_box(font, text, at, origin)
		var on_pane := box.position.x >= 0.0 and box.position.y >= 0.0 \
				and box.end.x <= canvas.x and box.end.y <= canvas.y
		var clear := avoid == Vector2.INF or not box.grow(PIP_CLEARANCE).has_point(at + avoid)
		var free := taken.all(func(other: Rect2) -> bool: return not box.intersects(other))
		if on_pane and clear and free:
			return origin
	return right


## The canvas box the text [param text] (one line or more) covers when its
## first line's baseline starts [param origin] from a mark at [param at].
static func label_box(font: Font, text: String, at: Vector2, origin: Vector2) -> Rect2:
	var size := label_size(font, text)
	return Rect2(at + origin + Vector2(0.0, -LABEL_SIZE), Vector2(size.x, size.y + 3.0 - (font.get_height(LABEL_SIZE) - LABEL_SIZE)))


## [param text]'s width (its longest line) and height, every line, at LABEL_SIZE.
static func label_size(font: Font, text: String) -> Vector2:
	return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)


## The bay the player's ship is cleared for, marked where it is (owner: a
## status line and a marker on the bay).
func _draw_bay(own: Ship, font: Font) -> void:
	var at := cleared_bay_position(_galaxy, own)
	if at == Vector3.INF:
		return
	var mark := surface.mark(at)
	draw_set_transform_matrix(mark.frame)
	if mark.on_screen:
		draw_texture_rect(BAY_ICON, Rect2(-Vector2.ONE * BRACKET, Vector2.ONE * BRACKET * 2.0), false,
				BAY_COLOR)
		draw_string(font, Vector2(BRACKET + 4.0, -8.0),
				bay_text(own.comms.dock_status), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, BAY_COLOR)
	else:
		_draw_arrow(Vector2.ZERO, mark.angle, BAY_COLOR, false)


## The marker's words for the bay [param status] names.
static func bay_text(status: Dictionary) -> String:
	return "Dock here: " + DeckControl.bay_title(status.get("bay", ""))


## The player's patrol shift's next waypoint, marked where it is, with its
## hits and time left (Purse.patrol).
func _draw_waypoint(font: Font) -> void:
	var shift := _galaxy.purse.patrol
	var at := waypoint_position(_galaxy, shift)
	if at == Vector3.INF:
		return
	var mark := surface.mark(at)
	draw_set_transform_matrix(mark.frame)
	if mark.on_screen:
		draw_texture_rect(WAYPOINT_ICON, Rect2(-Vector2.ONE * BRACKET, Vector2.ONE * BRACKET * 2.0), false,
				WAYPOINT_COLOR)
		var text := mark_text(waypoint_text(shift, NetworkTime.tick, NetworkTime.tickrate),
				surface.eye().distance_to(at))
		draw_multiline_string(font, Vector2(BRACKET + 4.0, -8.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
				LABEL_SIZE, -1, WAYPOINT_COLOR)
	else:
		_draw_arrow(Vector2.ZERO, mark.angle, WAYPOINT_COLOR, false)


## Where [param shift]'s next waypoint is (world space), or INF with no shift
## or when this client doesn't know its anchor.
static func waypoint_position(galaxy: Galaxy, shift: Dictionary) -> Vector3:
	if galaxy == null or shift.is_empty():
		return Vector3.INF
	if shift.get("hyperspace", false):  # A place in hyperspace: nothing to mark outside it.
		var me := galaxy.zones.player_character(LocalGameManager.player_id)
		var there := me != null and me.current_ship != null \
				and me.current_ship.get_current_system() == galaxy.zones.hyperspace()
		return shift.point if there else Vector3.INF
	var anchor := DockStatusLabel.find_carrier(galaxy, {"carrier": shift.anchor_ship_id})
	if anchor == null:
		return Vector3.INF
	return PatrolRoute.anchor_frame(anchor) * (shift.point as Vector3)


## "Patrol: 3 hits, 4:12 left" for [param shift] at [param tick].
static func waypoint_text(shift: Dictionary, tick: int, tickrate: int) -> String:
	if shift.get("hyperspace", false):
		return "Patrol: point %d of %d" % [int(shift.next) + 1, shift.total]
	var left := maxi(0, (int(shift.ends_tick) - tick) / tickrate)
	return "Patrol: %d hit%s, %d:%02d left" % [shift.hits, "" if shift.hits == 1 else "s", left / 60, left % 60]


## Where [param own]'s cleared bay is (its middle, world space), or INF when
## it isn't cleared or this client doesn't know the carrier.
static func cleared_bay_position(galaxy: Galaxy, own: Ship) -> Vector3:
	if own == null or own.comms.dock_status.get("state", "") != "cleared":
		return Vector3.INF
	var carrier := DockStatusLabel.find_carrier(galaxy, own.comms.dock_status)
	var bay := carrier.get_node_or_null(NodePath(own.comms.dock_status.get("bay", ""))) as Node3D if carrier else null
	if bay == null:
		return Vector3.INF
	for child in bay.get_children():
		if child is CollisionShape3D:
			return (child as Node3D).global_position
	return bay.global_position


## The mark for a ship on [param side]: its shape tells hostile from not,
## whatever colours a player can tell apart.
static func icon_of(side: int) -> Texture2D:
	return HOSTILE_ICON if side == Side.HOSTILE else OTHER_ICON


## An edge arrow: filled for a hostile ship, a hollow outline for any other,
## so its shape says which as the marks' do (red/green colourblindness).
func _draw_arrow(at: Vector2, angle: float, color: Color, hostile: bool) -> void:
	var points := arrow_points(at, angle)
	if hostile:
		draw_colored_polygon(points, color)
	else:
		points.append(points[0])  # Closed.
		draw_polyline(points, color, 2.0, true)


## The three corners of an edge arrow at [param at] pointing along [param angle].
static func arrow_points(at: Vector2, angle: float) -> PackedVector2Array:
	var forward := Vector2.from_angle(angle)
	var side := forward.orthogonal()
	return PackedVector2Array([at + forward * 12.0, at - forward * 6.0 + side * 8.0,
			at - forward * 6.0 - side * 8.0])


## Where [param point] (world space) goes on a screen of [param size] seen by
## [param camera]: {on_screen, position, angle}. Off screen (or behind the
## camera), the position is on the screen's edge, EDGE_MARGIN in, and angle
## points from the middle toward the point.
static func place(camera: Camera3D, point: Vector3, size: Vector2) -> Dictionary:
	var local := camera.global_transform.affine_inverse() * point
	# In front of the camera and inside the screen, however far: not the
	# frustum, whose far plane (4 km by default) is what hides distant ships.
	if local.z < 0.0:
		var at := camera.unproject_position(point)
		if Rect2(Vector2.ZERO, size).has_point(at):
			return {"on_screen": true, "position": at, "angle": 0.0}
	# Its direction across the screen; straight behind the camera: below.
	var direction := Vector2(local.x, -local.y)
	if direction.length() < 0.001:
		direction = Vector2.DOWN
	var center := size / 2.0
	var half := center - Vector2.ONE * EDGE_MARGIN
	var scale := minf(half.x / maxf(absf(direction.x), 0.0001), half.y / maxf(absf(direction.y), 0.0001))
	return {"on_screen": false, "position": center + direction * scale, "angle": direction.angle()}


## The other objects in [param zone] (a System) besides [param own]: ships, and
## objects that aren't ships (a jump point). In hyperspace the host's player gets
## only those their side detects (FogOfWar.marks).
static func contacts_in(zone: Node, own: Ship) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	var system := zone as System
	if system == null:
		return out
	var galaxy := Galaxy.find_for(system)
	for ship in system.get_objects():
		if ship != own and not ship.is_queued_for_deletion() and (galaxy == null or galaxy.fog.marks(ship)):
			out.append(ship)
	return out


## How [param ship] stands to [param mine] (the player's faction; null: none)
## in a system that is or isn't an [param arena]: hostile first, then side.
## With the player's character [param me], an arena's rival wings of their air
## group count as hostile too (Hostility.hostile_to).
static func side_of(ship: SpaceObject, mine: Faction, arena := false, me: Character = null) -> int:
	var theirs := ship.faction_to(mine)
	if mine == null or theirs == null:
		return Side.OTHER
	if Hostility.hostile(mine, theirs, ship) or (me and Hostility.hostile_to(me, ship, arena)):
		return Side.HOSTILE
	return Side.OWN if theirs.top_faction == mine.top_faction else Side.OTHER


## A crewed fighter by its pilot's title and name; anything else by its own.
static func label_of(ship: SpaceObject) -> String:
	if ship is Ship and not ship.is_station and not ship.is_capital:
		for c in (ship as Ship).get_crew():
			if not c.is_queued_for_deletion():
				return c.titled_name()
	return String(ship.name)


static func distance_text(metres: float) -> String:
	if metres < 1000.0:
		return "%d m" % roundi(metres)
	if metres < 100000.0:
		return "%.1f km" % (metres / 1000.0)
	return "%d km" % roundi(metres / 1000.0)
