class_name EndScreen
extends PanelContainer
## Client: the game is over (WorldStatus.ended, PvE, owner 2026-12-07):
## "Babylon 5 lost", "Wave N reached", on every player's screen. A dedicated
## server's players see its countdown to the restart; a listen host gets
## Restart (the same scenario again, Galaxy.restart_world) and Menu (leave the
## game for the main menu, Galaxy.leave_requested). Gone when a new world starts.

const INTERVAL := 0.25

var _galaxy: Galaxy
var _headline := Label.new()
var _detail := Label.new()
var _countdown := Label.new()
var _restart := Button.new()
var _menu := Button.new()
var _since := INTERVAL


func _init() -> void:
	name = "EndScreen"
	visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	_headline.add_theme_font_size_override("font_size", 40)
	for label in [_headline, _detail, _countdown]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(label)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	box.add_child(buttons)
	_restart.text = "Restart"
	_menu.text = "Menu"
	buttons.add_child(_restart)
	buttons.add_child(_menu)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(420, 0)
	_galaxy = Galaxy.find_for(self)
	if _galaxy == null:
		return
	_galaxy.status.changed.connect(_refresh)
	_restart.pressed.connect(_galaxy.restart_world)
	_menu.pressed.connect(_galaxy.leave_requested.emit)
	set_process(DisplayServer.get_name() != "headless")
	_refresh()


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL or not visible:
		return
	_since = 0.0
	_countdown.text = countdown_text(_galaxy.status, NetworkTime.tick)


func _refresh() -> void:
	var status := _galaxy.status
	visible = status.over
	if not status.over:
		return
	_headline.text = status.headline()
	_detail.text = status.detail()
	_countdown.text = countdown_text(status, NetworkTime.tick)
	_countdown.visible = status.restart_tick >= 0
	var host := host_decides(status, multiplayer.has_multiplayer_peer() and multiplayer.is_server())
	_restart.visible = host
	_menu.visible = host


## The dedicated server's countdown line at server tick [param now], or empty.
static func countdown_text(status: WorldStatus, now: float) -> String:
	if status.restart_tick < 0:
		return ""
	return "Restarting in %d s" % WorldStatus.seconds_until(status.restart_tick, now)


## Restart and Menu are shown: a listen host's own screen, with no countdown.
static func host_decides(status: WorldStatus, is_server: bool) -> bool:
	return is_server and status.over and status.restart_tick < 0
