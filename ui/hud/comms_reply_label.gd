class_name CommsReplyLabel
extends Label
## Client: one line on the HUD with the last comms answer to the player's ship
## that isn't about docking (Ship.comms_reply, e.g. a jump gate's refusal from
## JumpGateControl). Shown for SHOW_USEC, then it goes. Sits under
## DockStatusLabel, which has the docking answers.

const INTERVAL := 0.25
## How long an answer is shown; nothing follows it to clear it.
const SHOW_USEC := 5_000_000

var _galaxy: Galaxy
var _since := 0.0


func _init() -> void:
	name = "CommsReplyLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 72.0  # A line under DockStatusLabel.
	offset_left = -260.0
	offset_right = 260.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var own := me.current_ship if me else null
	text = own.comms_reply if own else ""
	visible = own != null and shows(own, Time.get_ticks_usec())


## Whether [param ship]'s last comms answer is still shown at [param now_usec].
static func shows(ship: Ship, now_usec: int) -> bool:
	return ship.comms_reply != "" and now_usec - ship.comms_reply_usec <= SHOW_USEC
