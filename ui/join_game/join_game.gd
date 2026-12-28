extends VBoxContainer
## The join picker: what to play and where to start, on two tabs (owner, 2026-12-27; #89).
## Simple has the scenario's few starts for new players (Faction.track), each with what a
## player does there, and a place picked already. Advanced has every faction. A scenario
## with no tracks shows Advanced alone, without tabs.
## It only shows choices: the server offers the places and checks the pick (SpawnService).

## [param wing]: the wing of the spawn ship's air group picked, or empty.
signal request_spawn(faction_name: String, system_name: String, spawner_name: String, wing: String)
signal request_faction(faction_name: String)

enum Tab { SIMPLE, ADVANCED }

const REFUSED := "That start isn't open any more. Pick another."
const MORE_PLACES := "There are other places to start on the Advanced tab."

@onready var tabs: TabContainer = $Tabs
@onready var faction_tree := $Tabs/Advanced/HBoxContainer/FactionVBoxContainer/FactionTree
@onready var spawn_tree := $Tabs/Advanced/HBoxContainer/SpawnVBoxContainer/SpawnTree
## What a player does in the faction picked (Faction.description); blank without one.
@onready var description_label: Label = $Tabs/Advanced/FactionDescription
@onready var tracks: VBoxContainer = $Tabs/Simple/HBoxContainer/Tracks
@onready var start_tree: Tree = $Tabs/Simple/HBoxContainer/StartVBoxContainer/StartTree
## Why there is nowhere to start, or that the last pick was refused; hidden without either.
@onready var note_label: Label = $Note


var _factions: FactionRegistry
var _track_group := ButtonGroup.new()  # The Simple tab's buttons, each named by its faction (meta).
var _was_refused := false  # The last pick was, and nothing else has been picked since.


func build_faction_menu(factions: FactionRegistry) -> void:
	_factions = factions
	faction_tree.clear()
	spawn_tree.clear()  # Shown before (the player died): what it offered may be gone.
	start_tree.clear()
	$JoinFactionButton.disabled = true
	description_label.text = ""
	_was_refused = false
	_show_note("")
	faction_tree.set_column_title(0, "Factions")
	var root = faction_tree.create_item()
	root.set_text(0, "ROOT")
	for faction: Faction in factions.top_level():
		build_faction_tree(root, faction)
	_build_tracks(factions)
	visible = true
	queue_sort()


func build_faction_tree(parent_node, faction):
	var faction_child = faction_tree.create_item(parent_node)
	faction_child.set_text(0, faction.resource_name)
	faction_child.set_metadata(0, faction.description)
	if not faction.accept_players:
		faction_child.set_selectable(0, false)
	for child in faction.get_children():
		build_faction_tree(faction_child, child)


## The Simple tab's buttons, by Faction.track. The tab last used stays, unless there are none.
func _build_tracks(factions: FactionRegistry) -> void:
	for old in tracks.get_children():
		tracks.remove_child(old)
		old.queue_free()
	var starts := factions.all().filter(func(f: Faction) -> bool: return f.track > 0 and f.accept_players)
	starts.sort_custom(func(a: Faction, b: Faction) -> bool: return a.track < b.track)
	for faction: Faction in starts:
		var button := Button.new()
		button.text = faction.resource_name
		button.set_meta(&"faction", faction.resource_name)
		button.toggle_mode = true
		button.button_group = _track_group
		button.theme = preload("res://ui/menu_theme.tres")
		button.add_theme_font_size_override("font_size", 40)
		button.pressed.connect(_on_track_pressed)
		tracks.add_child(button)
		var about := Label.new()
		about.text = faction.description
		about.add_theme_font_override("font", ThemeDB.fallback_font)  # The menus' has no comma.
		about.add_theme_font_size_override("font_size", 24)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tracks.add_child(about)
	var had_tabs := tabs.tabs_visible
	tabs.tabs_visible = not starts.is_empty()
	if starts.is_empty():
		tabs.current_tab = Tab.ADVANCED
	elif not had_tabs:
		tabs.current_tab = Tab.SIMPLE


func _is_simple() -> bool:
	return tabs.current_tab == Tab.SIMPLE


## The places to start on the tab shown.
func _places() -> Tree:
	return start_tree if _is_simple() else spawn_tree


## The name of the faction picked on the tab shown, or "".
func _picked_faction() -> String:
	if _is_simple():
		var button := _track_group.get_pressed_button()
		return button.get_meta(&"faction") if button else ""
	var item: TreeItem = faction_tree.get_selected()
	return item.get_text(0) if item else ""


## Lists [param faction_name]'s spawn points, {system name: [ship name, ...]}
## from the server, if that faction is still the one picked. A ship with wings
## to pick in [param wings] ({system: {ship: {wing: pilots}}}, PvE) lists them
## under it, and a wing is picked rather than the ship. Each pickable row keeps
## what it stands for as metadata [system, ship, wing]. A military faction with
## more than one place (owner, 2026-12-27) has Random first, picked already: the
## server chooses (SpawnService.RANDOM). [param info]: SpawnService.start_info. The Simple
## tab leaves out the places it calls advanced, and has the first of the others picked already.
func show_spawn(faction_name: String, spawn_points: Dictionary, wings := {}, info := {}) -> void:
	if _picked_faction() != faction_name:
		return  # An answer for a faction picked before, or on the other tab.
	var tree := _places()
	var note: String = info.get("note", "")
	if _is_simple():
		var offered := spawn_points
		spawn_points = _without(offered, info.get("advanced", {}))
		if spawn_points.is_empty() and not offered.is_empty():
			note = (note + " " + MORE_PLACES).strip_edges()
	_show_note(note)
	tree.clear()
	$JoinFactionButton.disabled = true
	var root = tree.create_item()
	tree.set_column_title(0, "Places")
	root.set_text(0, "ROOT")
	if spawn_points.is_empty():
		var nowhere = tree.create_item(root)
		nowhere.set_text(0, "Nowhere to start now")
		nowhere.set_selectable(0, false)
	var faction := _factions.find_by_name(faction_name) if _factions else null
	var places := 0
	for system in spawn_points:
		places += spawn_points[system].size()
	var first: TreeItem = null  # What the Simple tab picks.
	if faction and faction.military and places > 1:
		var random = tree.create_item(root)
		random.set_text(0, "Random")
		random.set_metadata(0, ["", SpawnService.RANDOM, ""])
		random.select(0)
		$JoinFactionButton.disabled = false
		first = random
	for system in spawn_points:
		var system_child = tree.create_item(root)
		system_child.set_text(0, system)
		system_child.set_selectable(0, false)
		for point in spawn_points[system]:
			var spawn_child = tree.create_item(system_child)
			spawn_child.set_text(0, point)
			spawn_child.set_metadata(0, [system, point, ""])
			var ship_wings: Dictionary = wings.get(system, {}).get(point, {})
			if ship_wings.is_empty():
				if first == null:
					first = spawn_child
				continue
			spawn_child.set_selectable(0, false)
			spawn_child.set_metadata(0, null)  # A wing is picked, not the ship.
			for wing in ship_wings:
				var wing_child = tree.create_item(spawn_child)
				wing_child.set_text(0, "%s (%d)" % [wing, ship_wings[wing]])
				wing_child.set_metadata(0, [system, point, wing])
				if first == null:
					first = wing_child
	if _is_simple() and first:
		first.select(0)
		$JoinFactionButton.disabled = false
	visible = true
	queue_sort()


## [param points] ({system name: [ship name, ...]}) less those in [param left_out].
static func _without(points: Dictionary, left_out: Dictionary) -> Dictionary:
	var out := {}
	for system in points:
		var here: Array = points[system].filter(func(point: String) -> bool: return point not in left_out.get(system, []))
		if not here.is_empty():
			out[system] = here
	return out


## The server refused the last pick: shown again, with what it offers now.
func refused() -> void:
	_was_refused = true
	visible = true
	$JoinFactionButton.disabled = true
	_show_note("")
	_ask_places()


func _show_note(note: String) -> void:
	note_label.text = "\n".join([REFUSED if _was_refused else "", note]).strip_edges()
	note_label.visible = not note_label.text.is_empty()


## Asks for the places of the faction picked on the tab shown.
func _ask_places() -> void:
	var faction_name := _picked_faction()
	if faction_name:
		request_faction.emit(faction_name)


func _on_picked() -> void:
	_was_refused = false
	_show_note("")
	_places().clear()  # The last faction's, until the server answers.
	$JoinFactionButton.disabled = true
	_ask_places()


func _on_track_pressed() -> void:
	_on_picked()


func _on_tab_changed(_tab: int) -> void:
	if is_node_ready():
		_on_picked()  # The other tab's pick, whose places may have changed since.


func _on_faction_tree_item_selected() -> void:
	description_label.text = faction_tree.get_selected().get_metadata(0)
	_on_picked()


func _on_join_faction_button_pressed() -> void:
	var selected: TreeItem = _places().get_selected()
	var faction_name := _picked_faction()
	if selected == null or faction_name.is_empty() or selected.get_metadata(0) == null:
		return
	var at: Array = selected.get_metadata(0)
	request_spawn.emit(faction_name, at[0], at[1], at[2])


func _on_spawn_tree_item_selected() -> void:
	#TODO: on clicking the different spawnpoints, the camera switches views
	$JoinFactionButton.disabled = false
