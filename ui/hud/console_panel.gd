class_name ConsolePanel
extends VBoxContainer
## Client: the consoles aboard the player's ship, left of the HUD (HudLayer):
## each with its capabilities, who sits there and a button, Take where the
## player may sit, Leave where they sit; greyed with the reason where they may
## not (rank, side, full of players). Consoles slice 1 (owner, 2026-11-29: a
## console list on the HUD). Take and Leave go to the server
## (Ship.request_console, request_leave_console), which checks them again.
##
## Shown aboard a capital ship or station, or a craft with more than one seat:
## a one-seat fighter has nothing to switch to. Who sits where comes from each
## character's replicated seat, so a client knows it as the server does.

signal take_requested(ship: Ship, path: NodePath)
signal leave_requested(ship: Ship)

## How often it looks for changes, in seconds.
const INTERVAL := 0.5

var _galaxy: Galaxy
var _since := 0.0
var _shown_hash := 0


func _init() -> void:
	name = "ConsolePanel"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 280 px wide, 16 px in from the left edge, below the middle.
	set_anchors_preset(Control.PRESET_CENTER_LEFT)
	offset_left = 16.0
	offset_right = 296.0
	_galaxy = Galaxy.find_for(self)
	take_requested.connect(func(ship: Ship, path: NodePath) -> void: ship.request_console.rpc_id(1, path))
	leave_requested.connect(func(ship: Ship) -> void: ship.request_leave_console.rpc_id(1))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	refresh(_galaxy.zones.player_character(LocalGameManager.player_id))


## Shows the consoles aboard [param me]'s ship, rebuilt only when what it shows
## changed, so buttons stay put under the mouse. Nothing when there is nothing
## to switch between.
func refresh(me: Character) -> void:
	var ship := me.current_ship if me else null
	var rows: Array[Dictionary] = []
	if ship and shows_for(ship):
		rows = entries(ship, me)
	var h := var_to_str([rows.map(func(r: Dictionary) -> Array:
			return [r.path, r.occupants, r.why, r.mine]), me.rank if me else -1]).hash()
	if h == _shown_hash and (get_child_count() > 0 or rows.is_empty()):
		return
	_shown_hash = h
	for child in get_children():
		child.queue_free()
	visible = not rows.is_empty()
	if rows.is_empty():
		return
	var title := Label.new()
	title.text = "Consoles aboard %s  (you: %s)" % [ship.name, me.rank_name() if me.rank_name() else "rank %d" % me.rank]
	add_child(title)
	for r: Dictionary in rows:
		add_child(_row(ship, r))


func _row(ship: Ship, r: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var who: String = ", ".join(r.occupants) if not r.occupants.is_empty() else "empty"
	label.text = "%s (%s)\n  %s%s" % [r.name, r.capabilities, who, ("  -  " + r.why) if r.why else ""]
	row.add_child(label)
	var button := Button.new()
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	if r.mine:
		button.text = "Leave"
		button.pressed.connect(func() -> void: leave_requested.emit(ship))
	else:
		button.text = "Take"
		button.disabled = r.why != ""
		var path: NodePath = r.path
		button.pressed.connect(func() -> void: take_requested.emit(ship, path))
	row.add_child(button)
	if r.why and not r.mine:
		label.modulate = Color(1, 1, 1, 0.5)
	return row


## Whether [param ship] gets a console list: a capital ship or station, or a
## craft with more than one console or seat.
static func shows_for(ship: Ship) -> bool:
	var consoles := CrewConsoles.consoles_of(ship)
	if consoles.is_empty():
		return false
	if ship.is_capital or ship.is_station or consoles.size() > 1:
		return true
	return consoles[0].seats != 1


## One entry per console aboard [param ship], as [param me] sees it:
## {path (from the ship), name, capabilities (names), occupants ("Name (rank)",
## from the characters' seats), mine (I sit here), why (why I may not take it,
## "" when I may)}.
static func entries(ship: Ship, me: Character) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for console in CrewConsoles.consoles_of(ship):
		var seated: Array[Character] = []
		for c in ship.get_crew():
			if c.current_console == console and not c.is_queued_for_deletion():
				seated.append(c)
		var mine := me != null and me.current_console == console
		var why := ""
		if not mine:
			why = console.refusal(me) if me else "nobody"
			var all_players := seated.all(func(c: Character) -> bool: return c.is_player())
			if why == "" and console.seats > 0 and seated.size() >= console.seats and all_players:
				why = "full"
		out.append({
			"path": ship.get_path_to(console),
			"name": String(console.name),
			"capabilities": ", ".join(console.capabilities.map(func(c: ConsoleCapability) -> String:
					return String(c.name))),
			"occupants": seated.map(func(c: Character) -> String:
					return "%s (%s)" % [c.name, c.rank_name()] if c.rank_name() else String(c.name)),
			"mine": mine,
			"why": why,
		})
	return out
