class_name WaveCountdownLabel
extends Label
## Client: the enemy waves at the top of the HUD (PvE, owner 2026-12-07): the
## last wave and the time to the next, from Galaxy.status (WorldStatus, sent by
## the server). Hidden in a world without waves and once the game is over.

const INTERVAL := 0.25

var _galaxy: Galaxy
var _since := INTERVAL


func _init() -> void:
	name = "WaveCountdownLabel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 8.0
	offset_left = -200.0
	offset_right = 200.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	text = text_for(_galaxy.status, NetworkTime.tick)
	visible = text != ""


## The line for [param status] at server tick [param now]: "Wave 2 - next in
## 0:45", "First wave in 0:30", or empty (no waves coming, or the game is over).
static func text_for(status: WorldStatus, now: float) -> String:
	if status.over or status.next_wave_tick < 0:
		return ""
	var seconds := WorldStatus.seconds_until(status.next_wave_tick, now)
	var clock := "%d:%02d" % [seconds / 60, seconds % 60]
	if status.wave == 0:
		return "First wave in " + clock
	return "Wave %d - next in %s" % [status.wave, clock]
