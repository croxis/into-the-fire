class_name MeritLabel
extends Label
## Client: the player's own merit (Purse.merit, #111), left of their objectives. Out in a small craft:
## what they just earned or lost, and what being shot down now would cost. Aboard a base:
## their rank, merit, and what the next rank needs. Steady, never flashing. Nothing where
## their faction gives no merit.

const INTERVAL := 0.25
## How long "+10 merit" is shown; what comes meanwhile is added to it.
const SHOW_USEC := 4_000_000

var _galaxy: Galaxy
var _since := 0.0
var _last := {}  # Purse.merit at the last look.
var _change := 0
var _changed_usec := 0


func _init() -> void:
	name = "MeritLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_top = 8.0
	offset_left = -692.0
	offset_right = -332.0  # Left of ObjectivesPanel.
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	look(_galaxy.purse.merit, me != null and Merit.is_aboard(me), Time.get_ticks_usec())


## Shows [param merit] (Purse.merit) at [param now_usec].
func look(merit: Dictionary, aboard: bool, now_usec: int) -> void:
	if now_usec - _changed_usec > SHOW_USEC:
		_change = 0
	if merit.is_empty() or merit.get("faction") != _last.get("faction"):
		_change = 0  # Another faction's merit, or the first word of it: nothing was earned.
	elif merit.total != _last.total:
		_change += merit.total - _last.total
		_changed_usec = now_usec
	_last = merit
	text = text_for(merit, aboard, _change)
	visible = text != ""


## [param change]: what they earned or lost just now.
static func text_for(merit: Dictionary, aboard: bool, change: int) -> String:
	if merit.is_empty():
		return ""
	var lines := PackedStringArray()
	if change != 0:
		lines.append("%+d merit" % change)
	if aboard:
		var standing := "%s, %d merit" % [merit.rank, merit.total]
		if merit.next:
			standing += ". %s at %d" % [merit.next, merit.needs]
		lines.append(standing)
	elif merit.next and merit.total >= merit.needs:
		lines.append("Dock to be promoted to %s. At risk: %d merit" % [merit.next, merit.at_risk])
	elif merit.at_risk > 0:
		lines.append("At risk: %d merit" % merit.at_risk)
	return "\n".join(lines)
