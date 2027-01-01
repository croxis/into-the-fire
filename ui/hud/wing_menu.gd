class_name WingMenu
extends VBoxContainer
## Client: the wing menu (G; #114): summon a wing, give it one of six orders by its number key or a click,
## or leave somebody else's. It opens for the whole wing; G again goes to one wingman, then the next, then all
## of it again. 0 closes it, and so does an order. In flight and aboard alike. A controller has
## the wheel's wing page (RadialMenu) for the same (WingOrders).
##
## Keys count with Shift or Ctrl held, unlike the comms menu's: those are thrust, and a leader gives
## orders while flying.

## Something was picked.
signal picked(option: Dictionary)

const BACKGROUND := Color(0.0, 0.0, 0.0, 0.7)

## Whom an order is for: a pilot ID, or 0 for all.
var who := 0
## What the player has selected, to attack or cover (HudLayer sets it).
var selector: TargetSelector

var _galaxy: Galaxy
var _options: Array[Dictionary] = []
var _kind := WingOrders.Kind.NO_WING  # As it was opened.


func _init() -> void:
	name = "WingMenu"
	visible = false


func _ready() -> void:
	# Where the comms menu opens: only one of the two is open at a time (HudLayer). Under the line with the
	# server's answer (CommsReplyLabel), which is often still there from the last order.
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_top = 104.0
	offset_left = -160.0
	offset_right = 160.0
	_galaxy = Galaxy.find_for(self)
	if _galaxy:
		_galaxy.wing_roster.changed.connect(_on_roster_changed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("wing_menu"):
		if _can_open():
			press()
			get_viewport().set_input_as_handled()
	elif visible and event is InputEventKey and event.pressed and not event.echo and _can_open():
		var n := number_of(event)
		if n == 0:
			close()
			get_viewport().set_input_as_handled()
		elif n > 0 and n <= _options.size():
			choose(n - 1)
			get_viewport().set_input_as_handled()


## The number key [param key] is, or -1. By its place too: a French keyboard needs Shift for digits.
static func number_of(key: InputEventKey) -> int:
	for code: int in [key.keycode, key.physical_keycode]:
		if code >= KEY_0 and code <= KEY_9:
			return code - KEY_0
	return -1


## Whether there is anyone to use it, and no menu over the game: it stays open behind the main
## menu, where its keys must do nothing.
func _can_open() -> bool:
	var menu := get_tree().get_first_node_in_group(RadialMenu.MENU_GROUP) as Control
	return _galaxy != null and _galaxy.zones.player_character(LocalGameManager.player_id) != null \
			and not (menu and menu.is_visible_in_tree())


## G: opens it, or goes on to the next wingman. With nobody to pick, closes it.
func press() -> void:
	if not visible:
		who = 0
		_kind = WingOrders.kind_of(_galaxy.wing_roster)
		_show()
	elif _kind == WingOrders.Kind.LEADER:
		who = WingOrders.next_who(_galaxy.wing_roster, who)
		_show()
	else:
		close()


func close() -> void:
	visible = false


## Picks option [param index] and closes the menu; one that is off does nothing.
func choose(index: int) -> void:
	var option := _options[index]
	if option.action == "":
		return
	close()
	WingOrders.send(_galaxy, option, who)
	picked.emit(option)


func _on_roster_changed() -> void:
	if not visible:
		return
	if _galaxy.zones.player_character(LocalGameManager.player_id) == null:
		close()  # The world is gone.
	elif WingOrders.kind_of(_galaxy.wing_roster) != _kind:
		close()  # A 1 for "form up" would summon the next wing.
	else:
		_show()


## The target can change while it is open. What is asked for is always what stood there.
func _process(_delta: float) -> void:
	if visible and _can_open() and _options != _options_now():
		_show()


func _options_now() -> Array[Dictionary]:
	return WingOrders.options_for(_galaxy.wing_roster, who, _galaxy.zones.player_character(LocalGameManager.player_id),
			selector.target() if selector else null)


func _show() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_options = _options_now()
	_line(WingOrders.title_of(_galaxy.wing_roster, who))
	for i in _options.size():
		var button := Button.new()
		button.text = "%d. %s" % [i + 1, _options[i].text]
		button.disabled = _options[i].action == ""
		button.focus_mode = Control.FOCUS_NONE  # Keys stay with flying.
		button.pressed.connect(choose.bind(i))
		add_child(button)
	var key := " ".join(InputHints.texts([&"wing_menu"], InputHints.KEYBOARD))
	_line("%s: next   0: close" % key if _kind == WingOrders.Kind.LEADER else "0: close")
	visible = true
	queue_redraw()


## A dark ground: a cockpit's figures are drawn on the glass behind it.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, get_combined_minimum_size().y)).grow(6.0), BACKGROUND)


func _line(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
