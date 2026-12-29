class_name BeamCue
extends Control
## Client: how well the pilot's ship receives the tachyon beam it follows in
## hyperspace (owner, 2026-12-13): a circle straight ahead of the ship, dull
## grey with no signal, dull white up to 50%, turning bright green by 90%. With
## a signal below 90%, a purple arrow beside it points toward the beam's middle
## as the player sees it, turning with the view. With no signal there is no
## arrow: the pilot has lost the beam.
## Only for whoever flies the ship, and only in hyperspace. The numbers come
## from the server (BeamSense). Part of a targeting HUD (HudLayer.targeting).

const CIRCLE := preload("res://ui/crosshair/crosshair038.png")
const NO_SIGNAL := Color(0.45, 0.45, 0.45, 0.6)
const WEAK := Color(0.78, 0.78, 0.78, 0.75)
const STRONG := Color(0.25, 1.0, 0.35, 1.0)
const ARROW := Color(0.8, 0.3, 1.0, 1.0)
## The circle is WEAK up to here, and STRONG (and needs no arrow) from here.
const WEAK_UP_TO := 0.5
const STRONG_FROM := 0.9
## Half the icon's width, pixels (its ring is half that), and how far out the
## arrow's middle sits.
const HALF := 48.0
const ARROW_AT := 40.0
## "Straight ahead" is marked this far off, metres: past where the few metres
## between the pilot's eye and the ship's middle show.
const AHEAD := 100000.0

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "BeamCue"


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
	var own := ship_for(_galaxy.zones.player_character(LocalGameManager.player_id))
	if own == null or not surface.begin(self, _galaxy):
		return
	var mark := surface.mark(own.global_position - own.global_basis.z * AHEAD)
	if not mark.on_screen:
		return
	draw_set_transform_matrix(mark.frame)  # Its middle is the origin.
	draw_texture_rect(CIRCLE, Rect2(-Vector2.ONE * HALF, Vector2.ONE * HALF * 2.0), false,
			color_for(own.beam.strength))
	if shows_arrow(own.beam.strength):
		var angle := surface.across(own.beam.toward).angle()
		draw_colored_polygon(ContactBrackets.arrow_points(Vector2.from_angle(angle) * ARROW_AT, angle), ARROW)


## The ship [param me] flies in hyperspace, or null: no cue.
static func ship_for(me: Character) -> Ship:
	var ship := VortexCue.flown_by(me)
	var system := ship.get_current_system() if ship else null
	var galaxy := Galaxy.find_for(system) if system else null
	return ship if galaxy and galaxy.zones.hyperspace() == system else null


## [param strength] as a whole percent; a signal too weak for one is 1, for 0 is a lost beam.
static func percent(strength: float) -> int:
	return maxi(1, roundi(strength * 100.0)) if strength > 0.0 else 0


static func color_for(strength: float) -> Color:
	if strength <= 0.0:
		return NO_SIGNAL
	return WEAK.lerp(STRONG, clampf(inverse_lerp(WEAK_UP_TO, STRONG_FROM, strength), 0.0, 1.0))


static func shows_arrow(strength: float) -> bool:
	return strength > 0.0 and strength < STRONG_FROM
