class_name ForwardMarker
extends Control
## Client: always shows the pilot which way is directly forward, the ship's nose
## (-Z), while they sit at a navigation station (a Helm). Crosshair180, the small
## reticle the old cockpit used for distant targets. Unlike the target marks it
## is on whether or not anything is selected.
## Only for whoever flies the ship. Part of a targeting HUD (HudLayer.targeting).

## How far ahead the mark is placed, metres. Far enough that the eye's offset from
## the nose makes no visible parallax.
const DISTANCE := 10000.0
const SIZE := Vector2(40.0, 40.0)
const COLOR := Color(1.0, 1.0, 1.0, 0.7)
const ICON := preload("res://ui/crosshair/crosshair180.png")

## What the marks are drawn on: the game window, unless a cockpit sets its glass.
var surface := HudSurface.new()

var _galaxy: Galaxy


func _init() -> void:
	name = "ForwardMarker"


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
	var mark := surface.mark(forward_point(own))
	draw_set_transform_matrix(mark.frame)
	draw_texture_rect(ICON, Rect2(-SIZE / 2.0, SIZE), false, COLOR)


## The point [param ship]'s nose points at, [constant DISTANCE] ahead (-Z).
static func forward_point(ship: Ship) -> Vector3:
	return ship.global_position - ship.global_basis.z * DISTANCE


## The ship [param me] flies from a Helm, or null: a forward mark is for the one
## who flies it, at a navigation station.
static func flown_by(me: Character) -> Ship:
	if me == null or me.current_ship == null or me.current_console == null:
		return null
	if me.current_console.get_capability(HelmCapability) == null:
		return null
	return me.current_ship
