class_name AccessPanel
extends VBoxContainer
## Client: who is captain aboard the player's ship, and for the captain, who
## may use its consoles (economy slice 7a, #35; owner 2026-12-22: an Access
## section by the console list, shown to the captain while aboard). Mode:
## anyone in the faction, rank X or higher, crew list only; people of the side
## aboard put on or taken off the crew list; Make captain (the captain, or the
## faction's leader). Every change goes to the server (Ship.request_set_access,
## request_crew_list, request_make_captain), which checks it again and sends
## everyone aboard the new view (Ship.access_view).
##
## Shown where the console list is (ConsolePanel.shows_for), asking the server
## for the view on boarding and every few seconds.

signal access_requested(ship: Ship, access: int, min_rank: int)
## [param id] is a pilot ID, or a player ID when [param player] (taking an away
## player off the list).
signal crew_requested(ship: Ship, id: int, on: bool, player: bool)
signal captain_requested(ship: Ship, pilot_id: int)

const MODES := ["Anyone in the faction", "Rank or higher", "Crew list only"]
## How often it looks for changes, and asks for the view, in seconds.
const INTERVAL := 0.5
const ASK_EVERY := 3.0

var _galaxy: Galaxy
var _since := 0.0
var _asked := 0.0
var _ship: Ship
var _shown_hash := 0


func _init() -> void:
	name = "AccessPanel"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Under the console list: 280 px wide, 16 px in, from 64 px above the bottom up.
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 16.0
	offset_right = 296.0
	offset_bottom = -64.0
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_galaxy = Galaxy.find_for(self)
	access_requested.connect(func(ship: Ship, access: int, min_rank: int) -> void:
			ship.request_set_access.rpc_id(1, access, min_rank))
	crew_requested.connect(func(ship: Ship, id: int, on: bool, player: bool) -> void:
			ship.request_crew_list.rpc_id(1, id, on, player))
	captain_requested.connect(func(ship: Ship, pilot_id: int) -> void:
			ship.request_make_captain.rpc_id(1, pilot_id))
	set_process(_galaxy != null and DisplayServer.get_name() != "headless")


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_asked += _since
	_since = 0.0
	var me := _galaxy.zones.player_character(LocalGameManager.player_id)
	var ship := me.current_ship if me else null
	if ship and ConsolePanel.shows_for(ship) and (ship != _ship or _asked >= ASK_EVERY):
		_asked = 0.0
		ship.request_access_view.rpc_id(1)
	_ship = ship
	refresh(me)


## Shows the access aboard [param me]'s ship, rebuilt only when it changed.
func refresh(me: Character) -> void:
	var ship := me.current_ship if me else null
	var view: Dictionary = ship.access_view if ship and ConsolePanel.shows_for(ship) else {}
	var people: Array[Dictionary] = people_of(ship, me, view) if not view.is_empty() else ([] as Array[Dictionary])
	var h := var_to_str([view, people, me.pilot_id if me else 0, ship.get_instance_id() if ship else 0]).hash()
	if h == _shown_hash and (get_child_count() > 0 or view.is_empty()):
		return
	_shown_hash = h
	for child in get_children():
		child.queue_free()
	visible = not view.is_empty()
	if view.is_empty():
		return
	var title := Label.new()
	var captain: String = view.captain_name if view.captain_name else "none"
	title.text = "Captain: %s  -  %s" % [captain, describe(view, ship)]
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(title)
	var captain_here := is_captain(view, me)
	if captain_here:
		add_child(_mode_row(ship, view))
	if captain_here or is_leader(view, me):
		for p: Dictionary in people:
			add_child(_person_row(ship, p, captain_here))


## How [param view]'s access reads: "anyone in the faction", "Lieutenant or
## higher", "crew list only".
static func describe(view: Dictionary, ship: Ship) -> String:
	match int(view.access):
		ShipOwnership.Access.RANK:
			var ranks := _ranks(ship)
			var min_rank := int(view.min_rank)
			return "%s or higher" % (ranks[min_rank] if min_rank < ranks.size() else "rank %d" % min_rank)
		ShipOwnership.Access.CREW_LIST:
			return "crew list only"
	return "anyone in the faction"


static func is_captain(view: Dictionary, me: Character) -> bool:
	return me != null and int(view.get("captain_pilot_id", 0)) == me.pilot_id and me.pilot_id != 0


static func is_leader(view: Dictionary, me: Character) -> bool:
	return me != null and me.pilot_id in view.get("leaders", [])


## The people of the ship's side aboard [param ship] (but [param me] when
## captain: a leader may name themselves), each
## {pilot_id, name, on_list, aboard}, then those on the crew list who aren't
## aboard.
static func people_of(ship: Ship, me: Character, view: Dictionary) -> Array[Dictionary]:
	var listed: Array = view.get("crew", []).duplicate()
	var out: Array[Dictionary] = []
	var side := ship.faction.top_faction if ship and ship.faction else null
	for c in ship.get_crew() if ship else []:
		if (c == me and is_captain(view, me)) or c.is_queued_for_deletion() or c.faction == null or c.faction.top_faction != side:
			continue
		var entry := _entry_of(listed, c)
		listed.erase(entry)
		out.append({"pilot_id": c.pilot_id, "player_id": c.get_player_id(), "name": String(c.name),
				"on_list": not entry.is_empty(), "aboard": true})
	for entry: Dictionary in listed:
		out.append({"pilot_id": int(entry.pilot_id), "player_id": int(entry.get("player_id", 0)),
				"name": "%s (away)" % entry.name, "on_list": true, "aboard": false})
	return out


## [param c]'s entry in the view's crew list (a player by player ID), or {}.
static func _entry_of(listed: Array, c: Character) -> Dictionary:
	for entry: Dictionary in listed:
		var player_id := int(entry.get("player_id", 0))
		if (player_id != 0 and player_id == c.get_player_id()) or (player_id == 0 and int(entry.pilot_id) == c.pilot_id):
			return entry
	return {}


func _mode_row(ship: Ship, view: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var mode := OptionButton.new()
	mode.mouse_filter = Control.MOUSE_FILTER_STOP
	for m in MODES:
		mode.add_item(m)
	mode.select(int(view.access))
	row.add_child(mode)
	var rank := OptionButton.new()
	rank.mouse_filter = Control.MOUSE_FILTER_STOP
	var ranks := _ranks(ship)
	for r in ranks if not ranks.is_empty() else PackedStringArray(["any"]):
		rank.add_item(r)
	rank.select(int(view.min_rank))
	rank.visible = int(view.access) == ShipOwnership.Access.RANK
	row.add_child(rank)
	mode.item_selected.connect(func(i: int) -> void: access_requested.emit(ship, i, rank.selected))
	rank.item_selected.connect(func(i: int) -> void: access_requested.emit(ship, mode.selected, i))
	return row


func _person_row(ship: Ship, p: Dictionary, captain_here: bool) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = p.name
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var pilot_id: int = p.pilot_id
	var player_id: int = p.get("player_id", 0)
	if captain_here:
		var on := CheckBox.new()
		on.text = "Crew"
		on.mouse_filter = Control.MOUSE_FILTER_STOP
		on.button_pressed = p.on_list
		on.toggled.connect(func(pressed: bool) -> void:
			if pressed or player_id == 0:
				crew_requested.emit(ship, pilot_id, pressed, false)  # On: whoever is aboard now.
			else:
				crew_requested.emit(ship, player_id, false, true))  # A player comes off by player ID.
		row.add_child(on)
	if p.aboard:  # A captain must be aboard.
		var make := Button.new()
		make.text = "Make captain"
		make.mouse_filter = Control.MOUSE_FILTER_STOP
		make.pressed.connect(func() -> void: captain_requested.emit(ship, pilot_id))
		row.add_child(make)
	return row


static func _ranks(ship: Ship) -> PackedStringArray:
	return ship.faction.get_ranks() if ship and ship.faction else PackedStringArray()
