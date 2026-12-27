class_name PriorityIndicator
extends Control
## Client: the priority target the captain named for the ship the player is
## aboard, as a diamond and a PRIORITY label, whatever console they sit at (a
## shipwide bracket, not a targeting HUD). Each crew member still picks their own
## target (T); this only shows what the ship is meant to fight. A commander
## (seated at a Command console) names their selected target with P, or clears
## it with P when none is selected. On screen only, for now.
## Shapes, not colours, tell it apart from the brackets.

const DIAMOND := 14.0
const LABEL := "PRIORITY"
const LABEL_SIZE := 13


var _galaxy: Galaxy
var surface := HudSurface.new()


func _init() -> void:
	name = "PriorityIndicator"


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
	var own := me.current_ship if me else null
	var target := named_ship(own)
	if target == null:
		return
	var system := System.find_for(own)
	var side := ContactBrackets.side_of(target, me.faction, system.arena, me)
	var mark := surface.mark(target.global_position)
	if not mark.on_screen:
		return
	draw_set_transform_matrix(mark.frame)
	var color: Color = ContactBrackets.COLORS[side]
	var diamond := PackedVector2Array([Vector2(0, -DIAMOND), Vector2(DIAMOND, 0),
			Vector2(0, DIAMOND), Vector2(-DIAMOND, 0), Vector2(0, -DIAMOND)])
	draw_polyline(diamond, color, 2.0)
	var font := get_theme_default_font()
	var width := font.get_string_size(LABEL, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	draw_string(font, Vector2(-width / 2.0, DIAMOND + LABEL_SIZE + 2.0), LABEL, HORIZONTAL_ALIGNMENT_LEFT, -1,
			LABEL_SIZE, color)
	draw_set_transform(Vector2.ZERO)


## The priority target of [param ship] (its ship_id in its system), or null: none
## named, or the client doesn't know that ship (fog of war).
static func named_ship(ship: Ship) -> Ship:
	if ship == null or ship.priority_target_id == 0:
		return null
	var system := System.find_for(ship)
	if system == null:
		return null
	for s in system.get_ships():
		if s.ship_id == ship.priority_target_id and s != ship:
			return s
	return null


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("priority_target"):  # P
		return
	if _galaxy == null:
		return
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	if own == null or me.current_console == null or me.current_console.get_capability(CommandCapability) == null:
		return
	var selected := _galaxy.hud.targets.target()
	if selected and not selected is Ship:
		return  # Only ships can be the priority (a jump point can't); the server checks too.
	own.crew.request_priority.rpc_id(1, selected.ship_id if selected else 0)
	get_viewport().set_input_as_handled()
