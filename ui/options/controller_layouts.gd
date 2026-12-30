class_name ControllerLayouts
extends RefCounted
## What a gamepad looks like on the keybinding screen: a picture, where each
## control sits on it, what the maker calls it, and which Godot inputs it stands for.
##
## Godot numbers joypad buttons by position (SDL layout): button 0 is always the
## bottom face button, whatever is printed on it. So a PlayStation pad and an Xbox
## pad share the same input events and differ only in the names and the picture.
## That is why a layout is data and there is no per-model code.
##
## The pictures are Kenney's CC0 silhouettes (`controllers/LICENSE.txt`), 64 x 64
## units. Anchors are in those units; only the face buttons and sticks are drawn
## in the art, so the others point at the nearest edge.

const XBOX := &"xbox"
const PLAYSTATION := &"playstation"
const SWITCH := &"switch"
const STICK := &"stick"

## Side of the picture a control's label goes on.
const LEFT := -1
const RIGHT := 1

const _LAYOUT_IDS: Array[StringName] = [XBOX, PLAYSTATION, SWITCH, STICK]

## Words in a device name that mean a flight stick or HOTAS rather than a gamepad.
## Godot reports these as joypads too, and without a gamepad mapping it gives their
## axes and buttons by raw number.
const _STICK_WORDS: Array[String] = [
	"joystick", "flight", "hotas", "throttle", "vkb", "gladiator", "virpil", "winwing",
	"thrustmaster", "t.16000", "warthog", "saitek", "x52", "x56", "extreme 3d", "honeycomb",
	"fighterstick", "combatstick",
]


## Picks the layout for a device from the name the OS reports (Input.get_joy_name).
## Flight sticks are recognised first. Other unknown pads, and Steam Input's
## virtual pad, get the Xbox layout: it is what SDL maps them to and the most common.
static func layout_for_joy_name(joy_name: String) -> StringName:
	var lower := joy_name.to_lower()
	for word in _STICK_WORDS:
		if lower.contains(word):
			return STICK
	for word in ["ps5", "ps4", "ps3", "dualsense", "dualshock", "playstation", "sony"]:
		if lower.contains(word):
			return PLAYSTATION
	for word in ["nintendo", "switch", "joy-con", "joycon", "pro controller"]:
		if lower.contains(word):
			return SWITCH
	return XBOX


static func layout_ids() -> Array[StringName]:
	return _LAYOUT_IDS.duplicate()


## One layout: {id, title, picture (res:// path), controls: Array[Dictionary]},
## plus `list: true` for a layout shown as a list beside the picture, with no callouts.
## A control is {id, name, anchor: Vector2, side: LEFT or RIGHT, slots: Array[Dictionary]}.
## A slot is one input the control can send:
##   {label, kind: &"button", index} or {label, kind: &"axis", axis, sign}.
## A plain button has one slot with an empty label; a stick or d-pad has several.
static func get_layout(id: StringName) -> Dictionary:
	match id:
		PLAYSTATION:
			return _playstation()
		SWITCH:
			return _switch()
		STICK:
			return _stick()
		_:
			return _xbox()


static func _xbox() -> Dictionary:
	return _build(XBOX, "Xbox", "res://ui/options/controllers/xbox_series.svg", {
		&"south": ["A", Vector2(43, 29), RIGHT],
		&"east": ["B", Vector2(47, 25), RIGHT],
		&"west": ["X", Vector2(39, 25), RIGHT],
		&"north": ["Y", Vector2(43, 21), RIGHT],
		&"lb": ["LB", Vector2(15, 19), LEFT],
		&"rb": ["RB", Vector2(49, 19), RIGHT],
		&"lt": ["LT", Vector2(21, 15.5), LEFT],
		&"rt": ["RT", Vector2(43, 15.5), RIGHT],
		&"back": ["View", Vector2(27.5, 22), LEFT],
		&"start": ["Menu", Vector2(36.5, 22), RIGHT],
		&"l_stick": ["Left stick", Vector2(20.5, 23.5), LEFT],
		&"r_stick": ["Right stick", Vector2(36, 32), RIGHT],
		&"dpad": ["D-pad", Vector2(25.5, 32.5), LEFT],
	}, _slots())


static func _playstation() -> Dictionary:
	var layout := _build(PLAYSTATION, "PlayStation", "res://ui/options/controllers/playstation5.svg", {
		&"south": ["Cross", Vector2(46.5, 29.5), RIGHT],
		&"east": ["Circle", Vector2(49.5, 26.5), RIGHT],
		&"west": ["Square", Vector2(43.5, 26.5), RIGHT],
		&"north": ["Triangle", Vector2(46.5, 23.5), RIGHT],
		&"lb": ["L1", Vector2(16, 19), LEFT],
		&"rb": ["R1", Vector2(48, 19), RIGHT],
		&"lt": ["L2", Vector2(20, 16.5), LEFT],
		&"rt": ["R2", Vector2(44, 16.5), RIGHT],
		&"back": ["Create", Vector2(24.5, 20.5), LEFT],
		&"start": ["Options", Vector2(39.5, 20.5), RIGHT],
		&"l_stick": ["Left stick", Vector2(25, 32), LEFT],
		&"r_stick": ["Right stick", Vector2(39, 32), RIGHT],
		&"dpad": ["D-pad", Vector2(18, 26), LEFT],
	}, _slots())
	# The touchpad button only exists on this layout.
	layout.controls.append({
		id = &"touchpad", name = "Touchpad click", anchor = Vector2(32, 22.5), side = RIGHT,
		slots = [_button("", JOY_BUTTON_TOUCHPAD)],
	})
	return layout


static func _switch() -> Dictionary:
	# Nintendo prints A on the right and B at the bottom: the opposite of the
	# SDL positions, so "south" is B here.
	return _build(SWITCH, "Nintendo Switch", "res://ui/options/controllers/switch_pro.svg", {
		&"south": ["B", Vector2(45, 28), RIGHT],
		&"east": ["A", Vector2(49, 25), RIGHT],
		&"west": ["Y", Vector2(41, 25), RIGHT],
		&"north": ["X", Vector2(45, 22), RIGHT],
		&"lb": ["L", Vector2(15, 19), LEFT],
		&"rb": ["R", Vector2(49, 19), RIGHT],
		&"lt": ["ZL", Vector2(21, 15.5), LEFT],
		&"rt": ["ZR", Vector2(43, 15.5), RIGHT],
		&"back": ["Minus", Vector2(28, 23), LEFT],
		&"start": ["Plus", Vector2(36, 23), RIGHT],
		&"l_stick": ["Left stick", Vector2(19, 24), LEFT],
		&"r_stick": ["Right stick", Vector2(38, 32), RIGHT],
		&"dpad": ["D-pad", Vector2(25, 32), LEFT],
	}, _slots())


## Puts input slots on each control. `places` maps a control id to
## [name, anchor, side]; `slots` maps the same ids to their inputs.
static func _build(id: StringName, title: String, picture: String, places: Dictionary,
		slots: Dictionary) -> Dictionary:
	var controls: Array[Dictionary] = []
	for control_id: StringName in places:
		var place: Array = places[control_id]
		controls.append({
			id = control_id, name = place[0], anchor = place[1], side = place[2],
			slots = slots[control_id],
		})
	return {id = id, title = title, picture = picture, controls = controls}


## A flight stick has no callout picture. Godot gives raw sticks no names, only
## axis and button numbers, and every maker lays them out differently, so a picture
## with labels would mislead. The page shows this generic picture beside a list of
## actions in which the player presses the input they want, as on the keyboard page.
## `list` tells the menu to do that.
static func _stick() -> Dictionary:
	return {id = STICK, title = "Flight stick", picture = "res://ui/options/controllers/flight_stick.svg",
			controls = [], list = true}


static func _slots() -> Dictionary:
	return {
		&"south": [_button("", JOY_BUTTON_A)],
		&"east": [_button("", JOY_BUTTON_B)],
		&"west": [_button("", JOY_BUTTON_X)],
		&"north": [_button("", JOY_BUTTON_Y)],
		&"lb": [_button("", JOY_BUTTON_LEFT_SHOULDER)],
		&"rb": [_button("", JOY_BUTTON_RIGHT_SHOULDER)],
		&"lt": [_axis("", JOY_AXIS_TRIGGER_LEFT, 1)],
		&"rt": [_axis("", JOY_AXIS_TRIGGER_RIGHT, 1)],
		&"back": [_button("", JOY_BUTTON_BACK)],
		&"start": [_button("", JOY_BUTTON_START)],
		&"l_stick": [
			_axis("Up", JOY_AXIS_LEFT_Y, -1), _axis("Down", JOY_AXIS_LEFT_Y, 1),
			_axis("Left", JOY_AXIS_LEFT_X, -1), _axis("Right", JOY_AXIS_LEFT_X, 1),
			_button("Click", JOY_BUTTON_LEFT_STICK),
		],
		&"r_stick": [
			_axis("Up", JOY_AXIS_RIGHT_Y, -1), _axis("Down", JOY_AXIS_RIGHT_Y, 1),
			_axis("Left", JOY_AXIS_RIGHT_X, -1), _axis("Right", JOY_AXIS_RIGHT_X, 1),
			_button("Click", JOY_BUTTON_RIGHT_STICK),
		],
		&"dpad": [
			_button("Up", JOY_BUTTON_DPAD_UP), _button("Down", JOY_BUTTON_DPAD_DOWN),
			_button("Left", JOY_BUTTON_DPAD_LEFT), _button("Right", JOY_BUTTON_DPAD_RIGHT),
		],
	}


static func _button(label: String, index: int) -> Dictionary:
	return {label = label, kind = &"button", index = index}


static func _axis(label: String, axis: int, sign_of: int) -> Dictionary:
	return {label = label, kind = &"axis", axis = axis, sign = sign_of}
