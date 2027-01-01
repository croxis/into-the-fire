class_name RadialMenu
extends Control
## Client: a menu for controllers (#99; owner, 2026-12-28): hold the radial_menu button,
## point with the stick or D-pad, let go to pick; the middle picks nothing. The upper half
## is comms with the target (CommsMenu.options_for), the lower the ship's own switches.
## Each thing has its fixed place, so a pilot learns the direction. A keyboard has C, G and
## its own keys, so a key bound to it does nothing.
##
## A second page has the wing (#114, WingOrders): summon one, or its six orders, clockwise from
## the top. While the wheel is open the target buttons work it instead: target_prev (LB) changes the page,
## and on the wing page target_next (RB) picks whom the order is for. It always opens on comms.
##
## The ship flies on meanwhile, but the stick that points doesn't steer (apply_to), nor for
## a moment after, while it springs back.

## Something was picked: a comms action, or "autobreak", "autospin", "aim", "wing".
signal picked(action: String)

## Clockwise from the top, 60 degrees each.
enum Place { UP, UP_RIGHT, DOWN_RIGHT, DOWN, DOWN_LEFT, UP_LEFT }
enum Page { COMMS, WING }

## The main menu is in this group: the wheel stays shut behind it.
const MENU_GROUP := &"main_menu"

## How far the stick must be pushed to point.
const POINTING := 0.5
## Seconds a choice outlives the stick's return to the middle: thumb and button seldom
## let go at once.
const LINGER := 0.15
## Seconds after letting go before the stick steers again.
const SETTLE := 0.3
## Comms that go beside the top, because a target can offer them with a docking request.
const BESIDE: Array[String] = ["request_escort", "cancel_escort", "request_crossing"]

const RADIUS := 170.0
const HOLE := 46.0
const FONT_SIZE := 16
const BACKGROUND := Color(0, 0, 0, 0.62)
const CHOSEN := Color(0.2, 0.5, 0.3, 0.85)
const LINE_COLOR := Color(0.78, 0.82, 0.84, 0.5)
const TEXT_COLOR := Color(1, 1, 1, 0.95)
const OFF_COLOR := Color(1, 1, 1, 0.4)

var selector: TargetSelector
var comms: CommsMenu
## The Place pointed at, or -1.
var chosen_place := -1
var page := Page.COMMS
## Whom a wing order is for: a pilot ID, or 0 for all.
var who := 0

var _galaxy: Galaxy
var _device := 0
var _plugged_in := false  # Whether _device was there as it opened.
var _items := {}  # Place -> {text, action}; action "" can't be picked.
var _kind := WingOrders.Kind.NO_WING  # What the wing page was about as it was turned to.
var _centred := 0.0  # Seconds since the stick came back to the middle.
var _settling := 0.0  # Seconds the stick still doesn't steer after letting go.
var _presses: Array[String] = []  # Switches for the next input the pilot sends.


func _init() -> void:
	name = "RadialMenu"
	visible = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_galaxy = Galaxy.find_for(self)
	set_process(DisplayServer.get_name() != "headless")


func _unhandled_input(event: InputEvent) -> void:
	if visible or not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	if event.is_action_pressed("radial_menu") and can_open():
		open(event.device)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	settle(delta)
	if not visible:
		return
	if not can_open() or (_plugged_in and not _device in Input.get_connected_joypads()):
		cancel()  # Unplugged, its buttons read as let go: not a choice.
		return
	if not Input.is_action_pressed("radial_menu"):
		release()
		return
	if page == Page.WING and WingOrders.kind_of(_galaxy.wing_roster) != _kind:
		cancel()  # The wing is over, or here: the places mean something else.
		return
	_items = _items_now()  # The target can change meanwhile (RB).
	point(_direction(_device), delta)


func _input(event: InputEvent) -> void:
	# Before the target selector, whose buttons these are.
	if visible and (event is InputEventJoypadButton or event is InputEventJoypadMotion) and take(event):
		get_viewport().set_input_as_handled()


## Turns the page or picks the next wingman, if [param event] says so. True when it was for the wheel.
func take(event: InputEvent) -> bool:
	if event.is_action_pressed("target_prev"):
		page = Page.WING if page == Page.COMMS else Page.COMMS
		who = 0
		_kind = WingOrders.kind_of(_galaxy.wing_roster)
	elif page == Page.WING and event.is_action_pressed("target_next"):
		who = WingOrders.next_who(_galaxy.wing_roster, who)
	else:
		return false
	_items = _items_now()
	queue_redraw()
	return true


## Whether there is anyone to use it, and no menu over the game.
func can_open() -> bool:
	var menu := get_tree().get_first_node_in_group(MENU_GROUP) as Control
	return _me() != null and not (menu and menu.is_visible_in_tree())


## Opens it for the pad [param device], nothing chosen.
func open(device: int) -> void:
	_device = device
	_plugged_in = device in Input.get_connected_joypads()
	chosen_place = -1
	page = Page.COMMS
	who = 0
	_items = _items_now()
	visible = true
	queue_redraw()


## The stick or D-pad points at [param direction] (y down), for [param delta] seconds.
func point(direction: Vector2, delta: float) -> void:
	if direction.length() >= POINTING:
		chosen_place = place_of(direction)
		_centred = 0.0
	else:
		_centred += delta
		if _centred > LINGER:
			chosen_place = -1
	queue_redraw()


## The button was let go: picks what is pointed at, and closes.
func release() -> void:
	visible = false
	_settling = SETTLE
	var item: Dictionary = _items.get(chosen_place, {})
	var action: String = item.get("action", "")
	chosen_place = -1
	if action == "":
		return
	if page == Page.WING:
		WingOrders.send(_galaxy, item, who)
		picked.emit("wing")
		return
	match action:
		"autobreak", "autospin":
			_presses.append(action)
		"aim":
			selector.cycle_subsystem()
		_:
			comms.say(_me(), action, selector.target())
	picked.emit(action)


## Closes it, nothing picked.
func cancel() -> void:
	visible = false
	chosen_place = -1
	_settling = SETTLE


## Time passes for the stick to spring back after letting go.
func settle(delta: float) -> void:
	_settling = maxf(_settling - delta, 0.0)


## Has its say in the controls just read into [param inputs] (Character._read_input): the
## switches picked, and no steering or slides from the stick and D-pad that point.
func apply_to(inputs: InputSynchronizer) -> void:
	inputs.autobreak_toggle = inputs.autobreak_toggle or "autobreak" in _presses
	inputs.autospin_toggle = inputs.autospin_toggle or "autospin" in _presses
	_presses.clear()
	if visible or _settling > 0.0:
		inputs.rotation_throttle = Vector3.ZERO
		inputs.throttle = Vector3(0, 0, inputs.throttle.z)


## The place [param direction] (y down) points at. Straight sideways, between two, is the
## upper one: a D-pad has no direction for it alone.
static func place_of(direction: Vector2) -> int:
	var up := maxf(-direction.y, 0.001) if absf(direction.y) < 0.001 else -direction.y
	return posmod(roundi(atan2(direction.x, up) / (TAU / 6.0)), 6)


## Where [param device]'s stick or D-pad points. Flight sticks' hats are D-pads to Godot.
static func _direction(device: int) -> Vector2:
	var pad := Vector2(
			int(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT)) - int(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_LEFT)),
			int(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_DOWN)) - int(Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_UP)))
	if pad != Vector2.ZERO:
		return pad
	return Vector2(Input.get_joy_axis(device, JOY_AXIS_LEFT_X), Input.get_joy_axis(device, JOY_AXIS_LEFT_Y))


func _me() -> Character:
	return _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null


func _items_now() -> Dictionary:
	var out := {}
	if page == Page.WING:
		var options := WingOrders.options_for(_galaxy.wing_roster, who, _me(), selector.target())
		for i in options.size():
			out[i] = options[i]
		return out
	var me := _me()
	var target := selector.target()
	for option in CommsMenu.options_for(me, target):
		var place: int = Place.UP_RIGHT if option.action in BESIDE else Place.UP
		if out.has(place):
			place = Place.UP_LEFT
		out[place] = option
	var flying := ForwardMarker.flown_by(me) != null
	var helm: HelmCapability = me.current_console.get_capability(HelmCapability) if flying else null
	out[Place.DOWN] = _switch("Autobreak", "autobreak", helm != null and helm.autobreak_works(), helm and helm.autobreak)
	out[Place.DOWN_LEFT] = _switch("Autospin", "autospin", helm != null, helm and helm.autospin)
	var parts := not TargetSelector.subsystems_of(target).is_empty()
	out[Place.DOWN_RIGHT] = {"text": "Aim at a part", "action": "aim" if parts else ""}
	return out


static func _switch(title: String, action: String, works: bool, on: bool) -> Dictionary:
	if not works:
		return {"text": title, "action": ""}
	return {"text": "%s: turn %s" % [title, "off" if on else "on"], "action": action}


## What stands over the wheel, and under it: the page, and the buttons that change it.
func captions() -> PackedStringArray:
	var layout := ControllerLayouts.layout_for_joy_name(Input.get_joy_name(_device))
	var turn := "".join(InputHints.texts([&"target_prev"], _device, layout))
	var next := "".join(InputHints.texts([&"target_next"], _device, layout))
	var under := PackedStringArray()
	if turn:
		under.append("%s: %s" % [turn, "wing" if page == Page.COMMS else "comms"])
	if next and page == Page.WING and _galaxy.wing_roster.leading:
		under.append("%s: next wingman" % next)
	return [WingOrders.title_of(_galaxy.wing_roster, who) if page == Page.WING else "Comms and ship", "   ".join(under)]


func _draw() -> void:
	var centre := size / 2.0
	var font := get_theme_default_font()
	var words := captions()
	for i in 2:
		var at := centre + Vector2(-RADIUS, -RADIUS - 14.0 if i == 0 else RADIUS + 26.0)
		var width := font.get_string_size(words[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		if width > 0.0:
			draw_rect(Rect2(centre.x - width / 2.0 - 6.0, at.y - FONT_SIZE - 1.0, width + 12.0, FONT_SIZE + 8.0), BACKGROUND)
		draw_string(font, at, words[i], HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2.0, FONT_SIZE, TEXT_COLOR)
	for place: int in Place.values():
		var from := TAU * (place - 0.5) / 6.0 - PI / 2.0
		var wedge := PackedVector2Array()
		for i in 13:
			wedge.append(centre + Vector2.from_angle(from + TAU / 6.0 * i / 12.0) * RADIUS)
		for i in 13:
			wedge.append(centre + Vector2.from_angle(from + TAU / 6.0 * (12 - i) / 12.0) * HOLE)
		var item: Dictionary = _items.get(place, {})
		var can: bool = item.get("action", "") != ""
		draw_colored_polygon(wedge, CHOSEN if place == chosen_place and can else BACKGROUND)
		wedge.append(wedge[0])
		draw_polyline(wedge, LINE_COLOR, 1.0, true)
		if item.is_empty():
			continue
		var at := centre + Vector2.from_angle(TAU * place / 6.0 - PI / 2.0) * (RADIUS + HOLE) / 2.0
		var lines := _wrapped(item.text)
		for i in lines.size():
			var width := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
			draw_string(font, at + Vector2(-width / 2.0, (i - lines.size() / 2.0) * 20.0 + 15.0), lines[i],
					HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT_COLOR if can else OFF_COLOR)


## [param text] in lines short enough for a wedge.
static func _wrapped(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for word in text.split(" "):
		if out.is_empty() or out[-1].length() + word.length() > 12:
			out.append(word)
		else:
			out[-1] += " " + word
	return out
