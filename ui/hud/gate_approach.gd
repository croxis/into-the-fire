class_name GateApproach
extends Control
## Client: the way in to the targeted jump gate (owner, 2026-12-22), for
## whoever flies the ship: a line straight out of the mouth its vortex will
## have, chevrons on it pointing in, and how far off that line the ship is, seen
## from the mouth. Flown along, the line goes through the middle of the mouth,
## clear of the walls; seen end on (one mark), the ship is on it. Green within
## LINED_UP_DEG, else amber.
##
## It shows before the gate opens, when there is no vortex to see yet. Once it
## is open, VortexCue shows the safe window and where the ship will cross it.
## Hidden while the gate is open for ships coming out (may_enter).
## Worked out from the gate this client sees: nothing is asked of the server.
## Part of a targeting HUD (HudLayer.targeting).

## How far out of the mouth the line runs, metres.
const LENGTH := 10000.0
## Metres between chevrons; the line is drawn between them.
const STEP := 1000.0
## Lined up within this many degrees of the line, seen from the mouth.
const LINED_UP_DEG := 5.0
const GOOD := Color(0.45, 1.0, 0.55, 0.9)
const OFF := Color(1.0, 0.75, 0.2, 0.9)
const CHEVRON := 7.0
const FONT_SIZE := 15

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "GateApproach"


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _galaxy == null or not surface.begin(self, _galaxy):
		return
	var own := VortexCue.flown_by(_galaxy.zones.player_character(LocalGameManager.player_id))
	var target := _galaxy.hud.targets.target()
	var mouth_node := mouth_of(target)
	if own == null or own.rides.entry or mouth_node == null or not may_enter(target) \
			or System.find_for(target) != System.find_for(own):
		return
	var mouth := mouth_node.global_transform.orthonormalized()
	var now := reading(mouth, own.global_position)
	var color := GOOD if now.lined_up else OFF
	var inner := {}  # The mark before, nearer the mouth.
	for point in line(mouth):
		var mark := surface.mark(point)
		if mark.on_screen and not inner.is_empty() and inner.on_screen:
			_draw_step(mark.frame.origin, inner.frame.origin, color)
		inner = mark
	var at := surface.mark(mouth.origin)
	if at.on_screen:
		draw_set_transform_matrix(at.frame)
		draw_arc(Vector2.ZERO, CHEVRON, 0.0, TAU, 24, color, 2.0, true)
	draw_set_transform_matrix(Transform2D())
	var font := ThemeDB.fallback_font
	var text := text_for(now)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	draw_string(font, Vector2((surface.canvas_size().x - width) / 2.0, surface.canvas_size().y * 0.35), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


## One step of the line, from [param outer] to [param inner] (canvas), with a
## chevron at its outer end pointing in. Seen end on it has no way to point.
func _draw_step(outer: Vector2, inner: Vector2, color: Color) -> void:
	draw_set_transform_matrix(Transform2D())
	draw_line(outer, inner, Color(color, color.a * 0.5), 1.5, true)
	if outer.distance_to(inner) < CHEVRON:
		return  # Too close together to tell apart: the line alone.
	var back := (outer - inner).normalized() * CHEVRON
	var side := back.orthogonal()
	draw_polyline(PackedVector2Array([outer + back + side, outer, outer + back - side]), color, 2.0, true)


## Whether to lead ships into jump gate [param gate]: not while it is open for
## ships coming out, whose blue vortex throws back what flies in. (Its direction
## stays as it was once it closes, so that only counts while it is open.)
static func may_enter(gate: SpaceObject) -> bool:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	return drive == null or drive.target != TimedEffect.Target.OPEN \
			or drive.direction() != JumpVortex.Direction.EXIT


## The mouth [param object]'s vortex will have, facing out along its +Z, or
## null: not a jump gate.
static func mouth_of(object: SpaceObject) -> Node3D:
	if object == null or object.get_component(JumpGateControl) == null:
		return null
	var drive := object.get_component(JumpDrive) as JumpDrive
	return drive.get_node_or_null(drive.vortex_at) as Node3D if drive else null


## The line's points (world), from the mouth out.
static func line(mouth: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in roundi(LENGTH / STEP) + 1:
		out.append(mouth * Vector3(0.0, 0.0, i * STEP))
	return out


## Where a ship at [param at] (world) is: {angle: degrees off the line, seen
## from the mouth (180: straight behind it), distance: metres from the mouth,
## lined_up}.
static func reading(mouth: Transform3D, at: Vector3) -> Dictionary:
	var local := mouth.affine_inverse() * at
	var angle := rad_to_deg(local.angle_to(Vector3.BACK)) if local.length() > 0.001 else 0.0
	return {"angle": angle, "distance": local.length(), "lined_up": angle <= LINED_UP_DEG}


static func text_for(now: Dictionary) -> String:
	return "APPROACH  %d° off  %.1f km" % [roundi(now.angle), now.distance / 1000.0]
