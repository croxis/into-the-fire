class_name VortexVisual
extends SpaceObjectComponent
## Draws a jump point's vortex in a VortexStyle (owner, 2026-12-05: the look is
## each client's choice). Only machines that draw make one: a dedicated server
## runs headless on machines without a GPU, so it has no style and the
## timeline plays nothing there (its timing is its own: TimedEffect).
##
## The style is a child named "Style"; it becomes the timeline's effect, and
## shows the direction now and whenever it changes.

## The style scene to draw with.
@export var style: PackedScene

var _style: VortexStyle


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		show_style(style)
	var vortex := object.get_component(JumpVortex) as JumpVortex if object else null
	if vortex:
		vortex.direction_changed.connect(_show_direction)


## The style it draws with now, or null (none yet, or a headless machine).
func current_style() -> VortexStyle:
	return _style


## Draws with [param scene] (a VortexStyle scene) from now on, in place of the
## one before. Called by _ready where it draws; tests call it directly.
func show_style(scene: PackedScene) -> void:
	if _style:
		_style.free()
		_style = null
	var timeline := object.get_component(VortexTimeline) as VortexTimeline if object else null
	if scene == null:
		if timeline:
			timeline.show_effect(NodePath())
		return
	_style = scene.instantiate() as VortexStyle
	_style.name = "Style"
	add_child(_style)
	if timeline:
		timeline.show_effect(timeline.get_path_to(_style.animation_player()))
	var vortex := object.get_component(JumpVortex) as JumpVortex if object else null
	_show_direction(vortex.direction if vortex else JumpVortex.Direction.ENTRY)


func _show_direction(direction: JumpVortex.Direction) -> void:
	if _style:
		_style.show_direction(direction)
