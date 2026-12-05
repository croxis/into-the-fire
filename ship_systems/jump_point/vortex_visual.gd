class_name VortexVisual
extends SpaceObjectComponent
## Draws a jump point's vortex in a VortexStyle (owner, 2026-12-05: the look is
## each client's choice). Only machines that draw make one: a dedicated server
## runs headless on machines without a GPU, so it has no style and the
## timeline plays nothing there (its timing is its own: TimedEffect).
##
## The style is a child named "Style"; it becomes the timeline's effect, and
## shows the direction now and whenever it changes.
##
## Which style: the player's graphics/vortex_style setting (a vortex_style
## content ID, chosen in the options menu), read when the point is made, so a
## change shows on vortices that open after it.

## The style when none is chosen, or the choice is gone (a removed mod's).
const DEFAULT_STYLE := &"b5:vortex_b5"
## Where the choice is kept (PlayerConfig, user://player_config.cfg).
const SETTING_SECTION := "graphics"
const SETTING_KEY := "vortex_style"

var _style: VortexStyle


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		show_style(Content.registry.load_scene(chosen_style()))
	var vortex := object.get_component(JumpVortex) as JumpVortex if object else null
	if vortex:
		vortex.direction_changed.connect(_show_direction)


## The style this player chose, or DEFAULT_STYLE.
static func chosen_style() -> StringName:
	return style_id_for(PlayerConfig.get_config(SETTING_SECTION, SETTING_KEY, ""))


## [param setting] if it names a vortex style, else DEFAULT_STYLE.
static func style_id_for(setting: Variant) -> StringName:
	if not (setting is String or setting is StringName) or str(setting).is_empty():
		return DEFAULT_STYLE
	var id := StringName(setting)
	if Content.registry.get_kind(id) != &"vortex_style":
		return DEFAULT_STYLE
	return id


## The ring scene of the style [param id], or null (it has none, or no such style).
static func ring_of(id: StringName) -> PackedScene:
	var style := Content.instantiate(id) as VortexStyle
	if style == null:
		return null
	var scene := style.ring
	style.free()
	return scene


## Every style for the options menu: [[id, title], ...] in manifest order.
static func style_choices() -> Array:
	var out := []
	for id in Content.registry.ids(&"vortex_style"):
		var style := Content.instantiate(id) as VortexStyle
		if style:
			out.append([id, style.title if not style.title.is_empty() else str(id)])
			style.free()
	return out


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
