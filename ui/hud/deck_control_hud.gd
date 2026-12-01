class_name DeckControlHud
extends VBoxContainer
## Client: the deck controller's HUD (deck control slice 2), shown while a
## player sits at a deck console (Console.hud_scene): the carrier's bays and
## their state, ships waiting to dock (Approve, Deny, Up, Down) and pilots
## waiting to launch (Approve, Deny when launches need approval: only while
## ships wait to dock). What it shows comes from the server
## (DeckControlCapability.view_changed); buttons ask the server, which checks.

## Emitted for each button: the capability sends it on (DeckControlCapability.ask).
signal action_requested(action: String, id: int)


func _ready() -> void:
	# 320 px wide, 16 px in from the right edge, below the middle.
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -336.0
	offset_right = -16.0
	show_view({})


## From Console._show_hud (HudLayer.show_console).
func bind_console(console: Console) -> void:
	var cap := console.get_capability(DeckControlCapability) as DeckControlCapability
	if cap == null:
		return
	cap.view_changed.connect(show_view)
	action_requested.connect(cap.ask)
	show_view({})  # Not cap.view: it may be from an earlier seating; the server sends anew.


## Rebuilds the panel from [param view] (DeckControl.view).
func show_view(view: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_label("Deck control" + ("" if view.get("manual", true) else " (automatic)"))
	for lane: Dictionary in view.get("lanes", []):
		_label("  %s: %s" % [lane.name, lane.state])
	var docks: Array = view.get("docks", [])
	_label("Waiting to dock: %d" % docks.size())
	for d: Dictionary in docks:
		_row(d, ["approve_dock", "deny_dock", "up", "down"], ["Approve", "Deny", "Up", "Down"])
	var launches: Array = view.get("launches", [])
	if not launches.is_empty():
		var approval: bool = view.get("launch_approval", false)
		_label("Waiting to launch: %d%s" % [launches.size(), "" if approval else " (automatic)"])
		for l: Dictionary in launches:
			if approval:
				_row(l, ["approve_launch", "deny_launch"], ["Launch", "Deny"])
			else:
				_label("  " + String(l.name))


func _label(text: String) -> void:
	var label := Label.new()
	label.text = text
	add_child(label)


func _row(entry: Dictionary, actions: Array, texts: Array) -> void:
	var row := HBoxContainer.new()
	row.name = "Row%d" % entry.id
	var label := Label.new()
	label.text = "  " + String(entry.name)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	for i in actions.size():
		var button := Button.new()
		button.text = texts[i]
		button.name = actions[i]
		var action: String = actions[i]
		var id: int = entry.id
		button.pressed.connect(func() -> void: action_requested.emit(action, id))
		row.add_child(button)
	add_child(row)
