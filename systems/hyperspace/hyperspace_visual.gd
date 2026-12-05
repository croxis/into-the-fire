class_name HyperspaceVisual
extends Node
## Draws hyperspace in a HyperspaceStyle (owner, 2026-12-05: the look is each
## client's choice, like the jump vortex's). Only machines that draw make one: a
## dedicated server runs headless on machines without a GPU, so it draws
## nothing here.
##
## The style is a child named "Style". Which style: the player's
## graphics/hyperspace_style setting (a hyperspace_style content ID), with
## graphics/hyperspace_quality and graphics/reduce_flashes. The options menu is
## open during play (Esc), so a change shows at once: the menu calls
## [method refresh] on the GROUP.

## The style when none is chosen, or the choice is gone (a removed mod's).
const DEFAULT_STYLE := &"b5:hyperspace_classic"
## Where the choice is kept (PlayerConfig, user://player_config.cfg).
const SETTING_SECTION := "graphics"
const SETTING_KEY := "hyperspace_style"
const QUALITY_KEY := "hyperspace_quality"
## Shared by every flashing effect, not only hyperspace's.
const REDUCE_FLASHES_KEY := "reduce_flashes"
## Every HyperspaceVisual; the options menu refreshes them.
const GROUP := &"hyperspace_visual"

var _style: HyperspaceStyle
var _style_id := &""


func _ready() -> void:
	add_to_group(GROUP)
	refresh()


## Draws with the player's settings as they are now: a new style if they chose
## another, and its quality and flashes. Nothing on a headless machine.
func refresh() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var id := chosen_style()
	if _style == null or id != _style_id:
		show_style(Content.registry.load_scene(id))
		_style_id = id
	if _style:
		_style.apply_settings(chosen_quality(), reduce_flashes())


## The player's hyperspace quality, or MEDIUM.
static func chosen_quality() -> HyperspaceStyle.Quality:
	return quality_for(PlayerConfig.get_config(SETTING_SECTION, QUALITY_KEY, HyperspaceStyle.Quality.MEDIUM))


## [param setting] as a quality: MEDIUM unless it is one.
static func quality_for(setting: Variant) -> HyperspaceStyle.Quality:
	if not setting is int or setting < HyperspaceStyle.Quality.LOW or setting > HyperspaceStyle.Quality.HIGH:
		return HyperspaceStyle.Quality.MEDIUM
	return setting as HyperspaceStyle.Quality


## Whether the player asked for reduced flashes (default off).
static func reduce_flashes() -> bool:
	return PlayerConfig.get_config(SETTING_SECTION, REDUCE_FLASHES_KEY, false) == true


## The style this player chose, or DEFAULT_STYLE.
static func chosen_style() -> StringName:
	return style_id_for(PlayerConfig.get_config(SETTING_SECTION, SETTING_KEY, ""))


## [param setting] if it names a hyperspace style, else DEFAULT_STYLE.
static func style_id_for(setting: Variant) -> StringName:
	if not (setting is String or setting is StringName) or str(setting).is_empty():
		return DEFAULT_STYLE
	var id := StringName(setting)
	if Content.registry.get_kind(id) != &"hyperspace_style":
		return DEFAULT_STYLE
	return id


## Every style for the options menu: [[id, title], ...] in manifest order.
static func style_choices() -> Array:
	var out := []
	for id in Content.registry.ids(&"hyperspace_style"):
		var style := Content.instantiate(id) as HyperspaceStyle
		if style:
			out.append([id, style.title if not style.title.is_empty() else str(id)])
			style.free()
	return out


## The style it draws with now, or null (none yet, or a headless machine).
func current_style() -> HyperspaceStyle:
	return _style


## Draws with [param scene] (a HyperspaceStyle scene) from now on, in place of
## the one before. Called by _ready where it draws; tests call it directly.
func show_style(scene: PackedScene) -> void:
	if _style:
		_style.free()
		_style = null
	_style_id = &""
	if scene == null:
		return
	_style = scene.instantiate() as HyperspaceStyle
	_style.name = "Style"
	add_child(_style)
	_style.apply_settings(chosen_quality(), reduce_flashes())
