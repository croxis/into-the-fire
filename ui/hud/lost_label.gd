class_name LostLabel
extends Label
## Client: the player's ship is lost in hyperspace, and how long it has left
## (LostInHyperspace; owner, 2026-12-28). From the deadline the server sends. A steady
## colour, never a flashing one.

const INTERVAL := 0.25
const COLOR := Color(1.0, 0.45, 0.25)

var _galaxy: Galaxy
var _since := INTERVAL


func _init() -> void:
	name = "LostLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 100.0  # Under CommsReplyLabel.
	offset_left = -320.0
	offset_right = 320.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = COLOR
	add_theme_font_size_override(&"font_size", 22)
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	text = text_for(me.current_ship if me else null, NetworkTime.tick)
	visible = text != ""


## The line for a player aboard [param ship] at server tick [param now]; "" when it isn't lost.
static func text_for(ship: Ship, now: float) -> String:
	if ship == null or not ship.lost.is_lost():
		return ""
	var seconds := ship.lost.seconds_left(now)
	return "LOST IN HYPERSPACE: find a beam, a beacon or a ship within %d:%02d" % [seconds / 60, seconds % 60]
