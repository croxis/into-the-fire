class_name StarMapScreen
extends PanelContainer
## Client: the map of the hyperspace network (#109; owner, 2026-12-31), on the `star_map` key: the stars
## the player's side knows, who claims them and the beams between, as NavCharts last told. It is
## drawn from that alone, so it changes with the world. Three views to choose from (StarMapLayout); the last
## used is kept on the player's computer.
##
## Picking a star shows the way there, leg by leg; picking it again, or Set course, makes it the
## course that CourseMarker guides along. The ship flies on meanwhile: a keyboard still steers it, a
## pad's stick and buttons work the map instead (apply_to).

const SECTION := "ui"
const KEY := "star_map_view"
const VIEWS := {StarMapLayout.View.TRANSIT: "transit", StarMapLayout.View.FLAT: "flat",
		StarMapLayout.View.COMPRESSED: "compressed"}

const MAP_SIZE := Vector2(780, 520)
const SIDE_WIDTH := 270.0
const FONT_SIZE := 18
const SMALL := 15
const TITLE_SIZE := 24
const STAR := 9.0
## Room round the outermost stars for their names.
const MARGIN := Vector2(90, 48)
const DIM := Color(1, 1, 1, 0.65)
const BEAM := Color(0.62, 0.5, 0.78, 0.8)
const NEUTRAL := Color(0.75, 0.75, 0.75)
const COURSE := CourseMarker.COLOR
## Top-level factions' colours, in their order in the world; their names stand beside them.
const SIDES: Array[Color] = [Color(0.4, 0.62, 1.0), Color(1.0, 0.45, 0.4), Color(0.95, 0.72, 0.3), Color(0.5, 0.85, 0.5),
		Color(0.8, 0.55, 1.0), Color(0.35, 0.85, 0.85), Color(1.0, 0.6, 0.8), Color(0.8, 0.8, 0.4)]
## With more beams than this only the way shown has its times on the map.
const TIMES_UP_TO := 12
## Seconds between looks at where the ship is.
const INTERVAL := 0.25
## Seconds after closing before a pad's stick steers again.
const SETTLE := 0.3

var view := StarMapLayout.View.COMPRESSED
## The star picked, a beacon ID; 0: none.
var picked := 0

var _galaxy: Galaxy
var _by_pad := false
var _since := 0.0
var _settling := 0.0
var _at := {}  # Star -> its place on _map.
var _route := PackedInt64Array()  # To the star picked, else the course.
var _stars := {}  # Star -> its button.
var _tabs := {}  # View -> its button.
var _map := Control.new()
var _name := _label(TITLE_SIZE)
var _about := _label(SMALL, DIM)
var _way := _label(SMALL)
var _set := Button.new()
var _keys := _label(SMALL, DIM)
var _nothing := _label(FONT_SIZE, DIM)


func _init() -> void:
	name = "StarMapScreen"
	visible = false
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.05, 0.04, 0.08, 0.93)
	back.border_color = Color(1, 1, 1, 0.25)
	back.set_border_width_all(1)
	back.set_content_margin_all(16.0)
	add_theme_stylebox_override("panel", back)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	var title := _label(TITLE_SIZE)
	title.text = "Hyperspace"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var group := ButtonGroup.new()
	for kind: StarMapLayout.View in [StarMapLayout.View.COMPRESSED, StarMapLayout.View.FLAT, StarMapLayout.View.TRANSIT]:
		var tab := _button(StarMapLayout.TITLES[kind], show_view.bind(kind))
		tab.toggle_mode = true
		tab.button_group = group
		_tabs[kind] = tab
		top.add_child(tab)
	top.add_child(_button("Close", close))
	box.add_child(top)
	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 16)
	_map.custom_minimum_size = MAP_SIZE
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	_nothing.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_nothing.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_nothing.text = "No charts of hyperspace here"
	_map.add_child(_nothing)
	middle.add_child(_map)
	middle.add_child(VSeparator.new())
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = SIDE_WIDTH
	side.add_theme_constant_override("separation", 10)
	for label: Label in [_name, _about, _way]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		side.add_child(label)
	_set = _button("Set course", func() -> void: toggle_course(picked))
	side.add_child(_set)
	middle.add_child(side)
	box.add_child(middle)
	box.add_child(_keys)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	view = saved_view()
	_galaxy = Galaxy.find_for(self)
	if _galaxy:
		_galaxy.charts.changed.connect(func() -> void:
				if visible:
					refresh())


## The view the player used last; COMPRESSED before they chose one.
static func saved_view() -> StarMapLayout.View:
	var found: Variant = VIEWS.find_key(PlayerConfig.get_config(SECTION, KEY, ""))
	return found if found != null else StarMapLayout.View.COMPRESSED


func _process(delta: float) -> void:
	_settling = maxf(_settling - delta, 0.0)
	if not visible:
		return
	if _me() == null:
		close()
		return
	_since += delta
	if _since >= INTERVAL:
		_since = 0.0
		_show_way()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"star_map") and not visible and _can_open():
		open(InputHints.device_of(event, InputHints.KEYBOARD) != InputHints.KEYBOARD)
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not visible or not _can_open() or get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var pad := InputHints.device_of(event, InputHints.KEYBOARD if not _by_pad else 0) != InputHints.KEYBOARD
	if pad != _by_pad:
		_use_pad(pad)
	if _galaxy.hud.radial.visible and pad:
		return  # The wheel's.
	var back := event as InputEventJoypadButton
	if event.is_action_pressed(&"star_map") or event.is_action_pressed(&"ui_cancel") \
			or (back and back.pressed and back.button_index == JOY_BUTTON_B):  # Cancel is Start here.
		close()
	elif event.is_action_pressed(&"target_next"):
		show_view(_next_view(1))
	elif event.is_action_pressed(&"target_prev"):
		show_view(_next_view(-1))
	else:
		return
	get_viewport().set_input_as_handled()


func _can_open() -> bool:
	var menu := get_tree().get_first_node_in_group(RadialMenu.MENU_GROUP) as Control
	return _me() != null and not (menu and menu.is_visible_in_tree())


## Opens it, on the course if there is one. [param by_pad]: with a controller.
func open(by_pad := false) -> void:
	visible = true
	picked = _galaxy.charts.course
	refresh()
	_use_pad(by_pad)


func close() -> void:
	visible = false
	if _by_pad:
		_settling = SETTLE


## Has its say in the controls just read into [param inputs] (Character._read_input): what a pad does
## here, it doesn't do to the ship.
func apply_to(inputs: InputSynchronizer) -> void:
	if (visible and _by_pad) or _settling > 0.0:
		inputs.rotation_throttle = Vector3.ZERO
		inputs.throttle = Vector3(0, 0, inputs.throttle.z)
		inputs.fire_primary = false
		inputs.fire_secondary = false


## Changes the view, and keeps it for next time.
func show_view(kind: StarMapLayout.View) -> void:
	if kind != view:
		view = kind
		PlayerConfig.set_config(SECTION, KEY, VIEWS[kind])
	refresh()


func _next_view(by: int) -> StarMapLayout.View:
	var kinds := _tabs.keys()
	return kinds[posmod(kinds.find(view) + by, kinds.size())]


## Picks star [param id]; the one picked already becomes the course, or stops being it.
func press(id: int) -> void:
	if id == picked:
		toggle_course(id)
	else:
		pick(id)


func pick(id: int) -> void:
	picked = id
	_show_way()


func toggle_course(id: int) -> void:
	var charts := _galaxy.charts
	charts.set_course(0 if id == charts.course else id)


## Draws the chart as it is now.
func refresh() -> void:
	var charts := _galaxy.charts
	var stars: Dictionary = charts.chart.stars
	if not stars.has(picked):
		picked = 0
	for kind: int in _tabs:
		_tabs[kind].set_pressed_no_signal(kind == view)  # Without a signal the group lets go of none.
	_at = place_all(charts.chart, view, MAP_SIZE)
	_nothing.visible = stars.is_empty()
	for id: int in _stars.keys():
		if not stars.has(id):
			_stars[id].queue_free()
			_stars.erase(id)
	for id: int in stars:
		if not _stars.has(id):
			_stars[id] = _star_button(id)
			_map.add_child(_stars[id])
		_stars[id].position = _at[id] - _stars[id].size / 2.0
	_show_way()


## Where each star of [param chart] is drawn in [param kind], on a map of [param size].
static func place_all(chart: Dictionary, kind: StarMapLayout.View, size: Vector2) -> Dictionary:
	var stars := {}
	for id: int in chart.stars:
		stars[id] = chart.stars[id].place / chart.m_per_ly
	var at := StarMapLayout.place(kind, stars, chart.beams)
	if at.is_empty():
		return at
	var box := Rect2(at.values()[0], Vector2.ZERO)
	for id: int in at:
		box = box.expand(at[id])
	var room := size - MARGIN * 2.0
	var zoom := minf(room.x / maxf(box.size.x, 0.001), room.y / maxf(box.size.y, 0.001))
	if box.size == Vector2.ZERO:
		zoom = 1.0
	for id: int in at:
		at[id] = size / 2.0 + (at[id] - box.get_center()) * zoom
	return at


func _show_way() -> void:
	var charts := _galaxy.charts
	var to := picked if picked else charts.course
	var me := _me()
	# In hyperspace only the pilot is sent the signal; others aboard would see an old one.
	_route = charts.route_from(BeamCue.ship_for(me), to) if to else PackedInt64Array()
	_name.text = charts.title_of(to) if to else "Pick a star"
	_about.text = about(charts, to, _galaxy.factions)
	_way.text = way_text(charts, to, _route)
	_set.visible = to != 0 and to != charts.chart.here
	_set.text = "Clear course" if to == charts.course else "Set course"
	var device: int = Input.get_connected_joypads()[0] if _by_pad and Input.get_connected_joypads() else InputHints.KEYBOARD
	var layout := ControllerLayouts.layout_for_joy_name(Input.get_joy_name(device)) if _by_pad else ControllerLayouts.XBOX
	_keys.text = "%s / %s: change the view    %s: close" % ["".join(InputHints.texts([&"target_prev"], device, layout)),
			"".join(InputHints.texts([&"target_next"], device, layout)), "".join(InputHints.texts([&"star_map"], device, layout))]
	for id: int in _stars:
		_stars[id].queue_redraw()
	_map.queue_redraw()


## Who claims star [param id], and whether its gate stands.
static func about(charts: NavCharts, id: int, factions: FactionRegistry) -> String:
	var star: Dictionary = charts.chart.stars.get(id, {})
	if star.is_empty():
		return ""
	if not star.charted:
		return "A beam leads here. Nobody on your side has explored it."
	var owner_faction := factions.get_by_id(star.owner) if star.owner else null
	var lines := PackedStringArray([owner_faction.resource_name if owner_faction else "Neutral space"])
	if not star.gate:
		lines.append("No jump gate: no way out here.")
	if id == charts.chart.here:
		lines.append("You are here.")
	if id == charts.course:
		lines.append("Your course.")
	return "\n".join(lines)


## The way to star [param to] by [param route], leg by leg, or why there is none.
static func way_text(charts: NavCharts, to: int, route: PackedInt64Array) -> String:
	if to == 0 or to == charts.chart.here:
		return ""
	if route.is_empty():
		return "No beams lead there." if charts.chart.here else "No signal: the pilot sees the way on a beam or near a beacon."
	var places := charts.places()
	var lines := PackedStringArray()
	if charts.chart.here == 0:
		lines.append("Next beacon: %s" % charts.title_of(route[0]))
	for i in range(1, route.size()):
		lines.append("%d. %s, %s" % [i, charts.title_of(route[i]),
				time_text(charts, BeamRoutes.length_of(places, route.slice(i - 1, i + 1)))])
	if route.size() > 2:
		lines.append("In all %s" % time_text(charts, BeamRoutes.length_of(places, route)))
	return "\n".join(lines)


## How long [param metres] take at the speed limit: "3:30 min".
static func time_text(charts: NavCharts, metres: float) -> String:
	if charts.chart.speed <= 0.0:
		return "%d km" % roundi(metres / 1000.0)
	var seconds := roundi(metres / charts.chart.speed)
	return "%d:%02d min" % [seconds / 60, seconds % 60]


## The colour of the top-level faction with ID [param id].
static func color_of(id: int, factions: FactionRegistry) -> Color:
	var at := factions.top_level().find(factions.get_by_id(id)) if id else -1
	return SIDES[at % SIDES.size()] if at >= 0 else NEUTRAL


func _draw_map() -> void:
	var charts := _galaxy.charts
	var beams: PackedInt64Array = charts.chart.beams
	var places := charts.places()
	var font := ThemeDB.fallback_font
	var shown := {}
	for i in range(1, _route.size()):
		shown[_pair(_route[i - 1], _route[i])] = true
	var lines: Array[PackedVector2Array] = []
	for i in range(0, beams.size() - 1, 2):
		var from: Vector2 = _at[beams[i]]
		var to: Vector2 = _at[beams[i + 1]]
		lines.append(StarMapLayout.bend(from, to) if view == StarMapLayout.View.TRANSIT else PackedVector2Array([from, to]))
	for lit: bool in [false, true]:  # The way shown goes over the rest.
		for i in lines.size():
			if shown.has(_pair(beams[i * 2], beams[i * 2 + 1])) == lit:
				_map.draw_polyline(lines[i], COURSE if lit else BEAM, 5.0 if lit else 2.0, true)
	for i in lines.size():
		var lit := shown.has(_pair(beams[i * 2], beams[i * 2 + 1]))
		if lit or lines.size() <= TIMES_UP_TO:
			var time := time_text(charts, (places[beams[i * 2]] as Vector3).distance_to(places[beams[i * 2 + 1]]))
			_write(font, _beside(lines[i], font.get_string_size(time, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL - 2)), time,
					SMALL - 2, COURSE if lit else DIM)
	for id: int in charts.chart.stars:
		var star: Dictionary = charts.chart.stars[id]
		var texts: Array[Array] = [[charts.title_of(id), SMALL, Color.WHITE if star.charted else DIM]]
		if star.charted and star.owner and _galaxy.factions.has_id(star.owner):
			texts.append([_galaxy.factions.get_by_id(star.owner).resource_name, SMALL - 2, color_of(star.owner, _galaxy.factions)])
		if id == charts.chart.here:
			texts.append(["You are here", SMALL - 2, Color.WHITE])
		var size := Vector2(0, 16.0 * texts.size())
		for text in texts:
			size.x = maxf(size.x, font.get_string_size(text[0], HORIZONTAL_ALIGNMENT_LEFT, -1, text[1]).x)
		var box := name_box(_at[id], size, lines)
		for i in texts.size():
			_write(font, box.position + Vector2(size.x / 2.0, 16.0 * i + 13.0), texts[i][0], texts[i][1], texts[i][2])


## Where what is written of a star at [param star] goes, [param size] big: below it, or right, left or above, the
## first with the fewest of [param lines] through it.
static func name_box(star: Vector2, size: Vector2, lines: Array[PackedVector2Array]) -> Rect2:
	var gap := STAR + 9.0
	var best := Rect2()
	var fewest := INF
	for at: Vector2 in [Vector2(-size.x / 2.0, gap), Vector2(gap, -size.y / 2.0), Vector2(-gap - size.x, -size.y / 2.0),
			Vector2(-size.x / 2.0, -gap - size.y)]:
		var box := Rect2(star + at, size)
		var through := 0 if Rect2(Vector2.ZERO, MAP_SIZE).encloses(box) else 100
		for line in lines:
			for i in line.size() - 1:
				if box.has_point(line[i]) or box.has_point(line[i + 1]) or _cuts(box, line[i], line[i + 1]):
					through += 1
		if through < fewest:
			fewest = through
			best = box
	return best


static func _cuts(box: Rect2, from: Vector2, to: Vector2) -> bool:
	return Geometry2D.segment_intersects_segment(from, to, box.position, box.end) != null \
			or Geometry2D.segment_intersects_segment(from, to, Vector2(box.end.x, box.position.y),
					Vector2(box.position.x, box.end.y)) != null


## Where text of [param size] goes, by its middle at the foot, to stand beside the longer part of [param line].
static func _beside(line: PackedVector2Array, size: Vector2) -> Vector2:
	var from := line[0]
	var to := line[1]
	if line.size() == 3 and line[1].distance_to(line[2]) > from.distance_to(to):
		from = line[1]
		to = line[2]
	var across := from.direction_to(to).orthogonal()
	if across.y > 0.01 or (absf(across.y) <= 0.01 and across.x < 0.0):
		across = -across  # Above it, or right of an upright one.
	var out := absf(across.x) * size.x / 2.0 + absf(across.y) * size.y / 2.0 + 5.0
	return (from + to) / 2.0 + across * out + Vector2(0, size.y * 0.3)


## [param text] centred on [param at], outlined, for it may lie on a beam.
func _write(font: Font, at: Vector2, text: String, font_size: int, color: Color) -> void:
	var from := at - Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x / 2.0, 0)
	_map.draw_string_outline(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0.05, 0.04, 0.08))
	_map.draw_string(font, from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


static func _pair(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## Star [param id]: a disc in its owner's colour, a dashed ring when uncharted, crossed out
## without a gate; ringed when picked, with a second ring for the course.
func _star_button(id: int) -> Button:
	var button := Button.new()
	button.flat = true
	button.size = Vector2.ONE * STAR * 4.0
	button.focus_mode = Control.FOCUS_ALL if _by_pad else Control.FOCUS_NONE
	button.pressed.connect(press.bind(id))
	button.focus_entered.connect(pick.bind(id))
	button.draw.connect(func() -> void:
			var star: Dictionary = _galaxy.charts.chart.stars.get(id, {})
			if star.is_empty():
				return
			var middle := button.size / 2.0
			if star.charted:
				var color := color_of(star.owner, _galaxy.factions)
				button.draw_circle(middle, STAR, color if star.gate else color.darkened(0.6))
				if not star.gate:
					button.draw_line(middle - Vector2.ONE * STAR, middle + Vector2.ONE * STAR, NEUTRAL, 2.0, true)
			else:
				button.draw_circle(middle, STAR, Color(0.05, 0.04, 0.08))
				for i in 8:
					button.draw_arc(middle, STAR, TAU * i / 8.0, TAU * (i + 0.55) / 8.0, 6, NEUTRAL, 2.0, true)
			if id == picked:
				button.draw_arc(middle, STAR + 4.0, 0.0, TAU, 32, Color.WHITE, 2.0, true)
			if id == _galaxy.charts.course:
				button.draw_arc(middle, STAR + 7.5, 0.0, TAU, 32, COURSE, 2.5, true))
	return button


## With a pad the stars and buttons take the focus; with keys they don't, for those fly the ship.
func _use_pad(on: bool) -> void:
	_by_pad = on
	for button: Button in _stars.values() + _tabs.values() + [_set]:
		button.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
	if on and not _stars.is_empty():
		var first: int = picked if picked else _galaxy.charts.chart.here
		(_stars.get(first, _stars.values()[0]) as Button).grab_focus()
	_show_way()


func _me() -> Character:
	return _galaxy.zones.player_character(LocalGameManager.player_id) if _galaxy else null


static func _label(font_size: int, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.modulate = color
	return label


static func _button(text: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 40.0
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	button.pressed.connect(pressed)
	return button
