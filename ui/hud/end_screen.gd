class_name EndScreen
extends Control
## Client: the game is over (WorldStatus.ended, PvE, owner 2026-12-07):
## "Babylon 5 lost", "Wave N reached", on every player's screen. A dedicated
## server's players see its countdown to the restart; a listen host gets
## Restart (the same scenario again, Galaxy.restart_world) and Menu (leave the
## game for the main menu, Galaxy.leave_requested). Gone when a new world starts.
##
## The whole window, letting clicks through except on its panel, centred by a
## CenterContainer and drawn over the HUDs shown after it (z_index). Anchoring
## the panel itself to the centre left it off the top-left corner (playtest
## 2026-12-08): a Control whose parent is a CanvasLayer.

const INTERVAL := 0.25

var _galaxy: Galaxy
var _panel := PanelContainer.new()
var _headline := Label.new()
var _detail := Label.new()
var _countdown := Label.new()
var _restart := Button.new()
var _menu := Button.new()
var _since := INTERVAL


func _init() -> void:
	name = "EndScreen"
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel.custom_minimum_size = Vector2(420, 0)
	var style := StyleBoxFlat.new()  # Solid: contact labels showed through the default.
	style.bg_color = Color(0.05, 0.06, 0.1, 0.95)
	style.set_content_margin_all(24)
	style.set_corner_radius_all(6)
	_panel.add_theme_stylebox_override("panel", style)
	center.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_panel.add_child(box)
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
