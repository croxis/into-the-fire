class_name VortexCue
extends Control
## Client: helps the pilot into an open jump vortex through its mouth, clear of
## its deadly walls (owner, 2026-12-05). For each vortex opening or open within
## [constant RANGE] of the pilot's ship:
## - a ring: the safe window, the mouth inset by the ship's radius and a margin
##   (VortexApproach.window). Yellow for an entry; blue for an exit, which
##   nobody enters.
## - where the ship crosses the mouth flying straight on: a ringed dot when that
##   is safe, an X when it isn't (shapes, not colours, tell them apart).
## - a warning when flying straight on touches the wall within
##   [constant WARN_SECONDS].
## While it is still opening its walls and mouth do nothing yet: only the ring,
## faint, shows where it will be.
## Only for whoever flies the ship (its helm), and not once it is in the cone:
## its ride in is not theirs to steer. Uses the replicated jump point and the
## pilot's own predicted ship, so the server needs nothing (it never draws).
## Part of a targeting HUD (HudLayer.targeting).

## How far from the mouth a vortex gets a cue, metres.
const RANGE := 20000.0
## How far ahead the crossing is shown, seconds.
const HORIZON := 30.0
## How soon a wall must be touched to warn, seconds.
const WARN_SECONDS := 10.0
## Points around the ring.
## Points around the ring (each one costs a ray on a cockpit's glass).
const RING_POINTS := 32
const ENTRY_COLOR := Color(1.0, 0.8, 0.25, 0.8)
const EXIT_COLOR := Color(0.45, 0.7, 1.0, 0.8)
const SAFE_COLOR := Color(0.45, 1.0, 0.55, 0.95)
const DANGER_COLOR := Color(1.0, 0.3, 0.25, 0.95)
const MARK_RADIUS := 8.0

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "VortexCue"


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
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := flown_by(me)
	if own == null:
		return
	var warning := ""
	for cue in cues_for(own, NetworkTime.tick):
		var frame: Transform3D = cue.frame
		var entry: bool = cue.entry
		var color := ENTRY_COLOR if entry else EXIT_COLOR
		if not cue.open:
			_draw_ring(frame, cue.window, Color(color, color.a * 0.4))
			continue
		_draw_ring(frame, cue.window, color)
		var p: Dictionary = cue.prediction
		if p.at.is_finite():
			_draw_crossing(frame * p.at, p.safe and entry)
		if p.wall < WARN_SECONDS:
			warning = "VORTEX WALL  %.1f s" % p.wall
		elif p.at.is_finite() and not entry and warning.is_empty():
			warning = "EXIT VORTEX: NO ENTRY"
	if not warning.is_empty():
		draw_set_transform_matrix(Transform2D())
		var font := ThemeDB.fallback_font
		var size := 18
		var width := font.get_string_size(warning, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := Vector2((surface.canvas_size().x - width) / 2.0, surface.canvas_size().y * 0.3)
		draw_string(font, at, warning, HORIZONTAL_ALIGNMENT_LEFT, -1, size, DANGER_COLOR)


## The ship [param me] flies (sits at its helm), or null.
static func flown_by(me: Character) -> Ship:
	if me == null or me.current_ship == null or me.current_console == null:
		return null
	if me.current_console.get_capability(HelmCapability) == null:
		return null
	return me.current_ship


## A cue for each vortex near [param own] that is opening or open at
## [param tick] (not collapsing), its ship outside it: {frame: the jump point's
## transform, entry: yellow, open: fully open (its walls kill, its mouth takes
## ships in), window: the safe window's half-widths, prediction:
## VortexApproach.predict}.
static func cues_for(own: Ship, tick: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var system := System.find_for(own)
	if system == null:
		return out
	for f: VortexForce in own.get_tree().get_nodes_in_group(VortexForce.GROUP):
		var point := f.object
		if point == null or point.is_queued_for_deletion() or System.find_for(point) != system:
			continue
		var timeline: VortexTimeline = point.get_component(VortexTimeline)
		var hazard: VortexHazard = point.get_component(VortexHazard)
		if timeline == null or hazard == null or timeline.target != TimedEffect.Target.OPEN \
				or timeline.since_tick < 0:
			continue
		var frame := point.global_transform
		if frame.origin.distance_to(own.global_position) > RANGE:
			continue
		var to_point := frame.affine_inverse()
		var radius := own.visual_radius()
		# Relative to the vortex: on a gate's rails it moves 2.26 km/s beside B5.
		var rails := point.get_component(OrbitRails) as OrbitRails
		var relative := own.linear_velocity - (rails.velocity() if rails else Vector3.ZERO)
		var prediction := VortexApproach.predict(hazard, to_point * own.global_position,
				to_point.basis * relative, radius, HORIZON)
		if prediction.inside:
			continue
		var vortex: JumpVortex = point.get_component(JumpVortex)
		out.append({"frame": frame, "entry": vortex == null or vortex.is_entry(), "open": timeline.is_open(tick),
				"window": VortexApproach.window(hazard, radius), "prediction": prediction})
	return out


## The safe window's ellipse on the mouth's plane, only where it is on screen.
func _draw_ring(frame: Transform3D, half: Vector2, color: Color) -> void:
	if half.x <= 0.0 or half.y <= 0.0:
		return
	draw_set_transform_matrix(Transform2D())
	var last := {}
	for i in RING_POINTS + 1:
		var angle := TAU * i / RING_POINTS
		var mark := surface.mark(frame * Vector3(half.x * cos(angle), half.y * sin(angle), 0.0))
		if mark.on_screen and not last.is_empty() and last.on_screen:
			draw_line(last.frame.origin, mark.frame.origin, color, 2.0, true)
		last = mark


## Where the ship crosses the mouth's plane (world): a ringed dot, or an X.
func _draw_crossing(at: Vector3, safe: bool) -> void:
	var mark := surface.mark(at)
	if not mark.on_screen:
		return
	draw_set_transform_matrix(mark.frame)
	if safe:
		draw_arc(Vector2.ZERO, MARK_RADIUS, 0.0, TAU, 24, SAFE_COLOR, 2.0, true)
		draw_circle(Vector2.ZERO, 2.0, SAFE_COLOR)
	else:
		var r := MARK_RADIUS * 0.8
		draw_line(Vector2(-r, -r), Vector2(r, r), DANGER_COLOR, 2.5)
		draw_line(Vector2(-r, r), Vector2(r, -r), DANGER_COLOR, 2.5)
