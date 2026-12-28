class_name HelpPanel
extends Control
## Client: help for new players, bottom right (#99): the controls useful at this moment
## (HelpTopics), by the player's own bindings on the device they are using (InputHints).
## A hint goes once they have used it a few times (HelpProgress), and all of it with the
## "Show Help" option. Steady, never flashing.

const INTERVAL := 0.25
## A control held or tapped again within this many seconds is still the same use, so a
## few quick taps don't take a hint away while it is being read.
const USE_GAP := 8.0
## How far an axis must go to count as used.
const AXIS_MOVED := 0.3
const MARGIN := 16.0
## Above a helm HUD's own lines (HelmHud: Assist), and its docking guide when that shows.
const HELM_BOTTOM := 92.0
const GUIDE_BOTTOM := 356.0
const PADDING := 12.0
const LINE := 23.0
const ROW := 34.0
const KEY_GAP := 6.0
const KEY_PADDING := 8.0
const TITLE_SIZE := 20
const FONT_SIZE := 16
const BACKGROUND := Color(0.0, 0.0, 0.0, 0.7)
const TITLE_COLOR := Color(0.45, 0.9, 0.55)
const TEXT_COLOR := Color(1, 1, 1, 0.92)
const KEY_COLOR := Color(0.16, 0.18, 0.2)
const KEY_EDGE := Color(0.78, 0.82, 0.84)

var progress := HelpProgress.new()
## The device the player last used: InputHints.KEYBOARD or a pad's ID.
var device := InputHints.KEYBOARD

## Tests: the kind of pad in hand, whatever is plugged in; "" to ask.
var pad_layout := &""

var _galaxy: Galaxy
var _axes := {}  # (device, axis) -> where it was when it last counted as moved.
var _since := 0.0
var _clock := 0.0
var _last_use := {}  # Control -> _clock when last used.
var _moment := HelpTopics.Moment.NONE  # The last one that wasn't NONE, and the ship they were in.
var _ship_id := 0
var _content := {}
var _keys_width := 0.0


func _init() -> void:
	name = "HelpPanel"
	visible = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _input(event: InputEvent) -> void:
	var motion := event as InputEventJoypadMotion
	if motion and not _moved(motion):
		return
	device = InputHints.device_of(event, device)


## Whether an axis has been pushed: a flight stick's throttle lever left at its end jitters
## there, so where a stick's axis is first seen is not use.
func _moved(motion: InputEventJoypadMotion) -> bool:
	var axis := Vector2i(motion.device, motion.axis)
	if absf(motion.axis_value) <= 0.5:
		_axes[axis] = 0.0
		return false
	var is_stick := layout_of(motion.device) == ControllerLayouts.STICK
	var from: float = _axes.get_or_add(axis, motion.axis_value if is_stick else 0.0)
	if absf(motion.axis_value - from) < AXIS_MOVED:
		return false
	_axes[axis] = motion.axis_value
	return true


func _process(delta: float) -> void:
	_clock += delta
	note_uses()
	_since += delta
	if _since >= INTERVAL:
		_since = 0.0
		update()


## Counts the shown controls the player uses now.
func note_uses() -> void:
	var modified := Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) \
			or Input.is_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_META)
	for row: Dictionary in _content.get("rows", []):
		for action: StringName in HelpTopics.actions_of(row.control, device):
			if Input.is_action_just_pressed(action) and counts(row.control, modified):
				use(row.control)
				break


## Whether pressing [param control] does anything with a modifier key [param modified]
## held: comms doesn't open then (CommsMenu), and Shift is thrust.
static func counts(control: StringName, modified: bool) -> bool:
	return not (modified and &"comms" in HelpTopics.CONTROLS[control].keys)


func use(control: StringName) -> void:
	if _clock - _last_use.get(control, -INF) >= USE_GAP:
		_last_use[control] = _clock
		progress.used(control)


## Looks at where the player is now.
func update() -> void:
	var now := HelpTopics.Moment.NONE
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	if HelpProgress.wanted():
		now = HelpTopics.moment_of(me, _galaxy)
	_note_moment(now, me.current_ship.ship_id if me and me.current_ship else 0)
	var content := HelpTopics.content(now, progress, device, layout_of(device))
	visible = not content.is_empty()
	if content != _content:
		_content = content
		queue_redraw()
	if visible:
		_place()


## The kind of pad [param pad] is, for its buttons' names.
func layout_of(pad: int) -> StringName:
	return pad_layout if pad_layout != &"" else ControllerLayouts.layout_for_joy_name(Input.get_joy_name(maxi(pad, 0)))


## Counts what the player has shown they know by where they are [param now], in the ship
## [param ship_id]: a launch (from a ready room into another ship), or a trip through
## hyperspace (once is enough) in a ship that came out again. A client can see them for a
## moment aboard but not seated yet (NONE), so that is passed over.
func _note_moment(now: HelpTopics.Moment, ship_id: int) -> void:
	const M := HelpTopics.Moment
	if now == M.NONE:
		return
	if now in [M.FLYING, M.HOSTILE, M.DOCKING, M.GATE]:
		if _moment == M.READY_ROOM and ship_id != _ship_id:
			progress.used(&"launch")
		elif _moment == M.HYPERSPACE and ship_id == _ship_id:
			progress.used(&"hyperspace", true)
	_moment = now
	_ship_id = ship_id


## What it says, a line each: the title, the words, then "W A S D: Turn".
func lines() -> PackedStringArray:
	var out := PackedStringArray()
	if _content.is_empty():
		return out
	out.append(_content.title)
	out.append_array(_content.words)
	for row: Dictionary in _content.rows:
		out.append("%s: %s" % [" ".join(row.keys), row.what])
	return out


func _place() -> void:
	var font := get_theme_default_font()
	_keys_width = 0.0
	var width := _width(font, _content.title, TITLE_SIZE)
	for line: String in _content.words:
		width = maxf(width, _width(font, line, FONT_SIZE))
	for row: Dictionary in _content.rows:
		var keys := 0.0
		for key: String in row.keys:
			keys += _width(font, key, FONT_SIZE) + KEY_PADDING * 2.0 + KEY_GAP
		_keys_width = maxf(_keys_width, keys)
	for row: Dictionary in _content.rows:
		width = maxf(width, _keys_width + PADDING + _width(font, row.what, FONT_SIZE))
	var bottom := MARGIN
	var helm := _galaxy.hud.console_hud as HelmHud
	if helm:
		bottom = GUIDE_BOTTOM if (helm.get_node("DockingGuide") as Control).visible else HELM_BOTTOM
	offset_right = -MARGIN
	offset_left = -MARGIN - width - PADDING * 2.0
	offset_bottom = -bottom
	offset_top = -bottom - PADDING * 2.0 - TITLE_SIZE - 8.0 - LINE * _content.words.size() - ROW * _content.rows.size()


static func _width(font: Font, text: String, font_size: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func _draw() -> void:
	if _content.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
	var font := get_theme_default_font()
	draw_string(font, Vector2(PADDING, PADDING + TITLE_SIZE * 0.85), _content.title, HORIZONTAL_ALIGNMENT_LEFT, -1,
			TITLE_SIZE, TITLE_COLOR)
	var y := PADDING + TITLE_SIZE + 8.0
	for line: String in _content.words:
		draw_string(font, Vector2(PADDING, y + FONT_SIZE), line, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT_COLOR)
		y += LINE
	for row: Dictionary in _content.rows:
		var x := PADDING
		var baseline := y + ROW * 0.68
		for key: String in row.keys:
			var box := Rect2(x, y + 3.0, _width(font, key, FONT_SIZE) + KEY_PADDING * 2.0, ROW - 7.0)
			draw_rect(box, KEY_COLOR)
			draw_rect(box, KEY_EDGE, false, 1.0)
			draw_string(font, Vector2(x + KEY_PADDING, baseline), key, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT_COLOR)
			x += box.size.x + KEY_GAP
		draw_string(font, Vector2(PADDING * 2.0 + _keys_width, baseline), row.what, HORIZONTAL_ALIGNMENT_LEFT, -1,
				FONT_SIZE, TEXT_COLOR)
		y += ROW
