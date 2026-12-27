extends VBoxContainer

## [param wing]: the wing of the spawn ship's air group picked, or empty.
signal request_spawn(faction_name: String, system_name: String, spawner_name: String, wing: String)
signal request_faction(faction_name: String)

@onready var faction_tree := $HBoxContainer/FactionVBoxContainer/FactionTree
@onready var spawn_tree := $HBoxContainer/SpawnVBoxContainer/SpawnTree
## What a player does in the faction picked (Faction.description); blank without one.
@onready var description_label: Label = $FactionDescription


var _factions: FactionRegistry


func build_faction_menu(factions: FactionRegistry) -> void:
	_factions = factions
	faction_tree.clear()
	spawn_tree.clear()  # Shown before (the player died): what it offered may be gone.
	$JoinFactionButton.disabled = true
	description_label.text = ""
	faction_tree.set_column_title(0, "Factions")
	var root = faction_tree.create_item()
	root.set_text(0, "ROOT")
	for faction: Faction in factions.top_level():
		build_faction_tree(root, faction)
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
			

## Lists [param faction_name]'s spawn points, {system name: [ship name, ...]}
## from the server, if that faction is still the one picked. A ship with wings
## to pick in [param wings] ({system: {ship: {wing: pilots}}}, PvE) lists them
## under it, and a wing is picked rather than the ship. Each pickable row keeps
## what it stands for as metadata [system, ship, wing]. A military faction with
## more than one place (owner, 2026-12-27) has Random first, picked already: the
## server chooses (SpawnService.RANDOM).
func show_spawn(faction_name: String, spawn_points: Dictionary, wings := {}) -> void:
	var picked: TreeItem = faction_tree.get_selected()
	if picked and picked.get_text(0) != faction_name:
		return  # An answer for a faction picked before.
	spawn_tree.clear()
	$JoinFactionButton.disabled = true
	var root = spawn_tree.create_item()
	spawn_tree.set_column_title(0, "test")
	root.set_text(0, "ROOT")
	if spawn_points.is_empty():
		var nowhere = spawn_tree.create_item(root)
		nowhere.set_text(0, "Nowhere to start now")
		nowhere.set_selectable(0, false)
	var faction := _factions.find_by_name(faction_name) if _factions else null
	var places := 0
	for system in spawn_points:
		places += spawn_points[system].size()
	if faction and faction.military and places > 1:
		var random = spawn_tree.create_item(root)
		random.set_text(0, "Random")
		random.set_metadata(0, ["", SpawnService.RANDOM, ""])
		random.select(0)
		$JoinFactionButton.disabled = false
	for system in spawn_points:
		var system_child = spawn_tree.create_item(root)
		system_child.set_text(0, system)
		system_child.set_selectable(0, false)
		for point in spawn_points[system]:
			var spawn_child = spawn_tree.create_item(system_child)
			spawn_child.set_text(0, point)
			spawn_child.set_metadata(0, [system, point, ""])
			var ship_wings: Dictionary = wings.get(system, {}).get(point, {})
			if ship_wings.is_empty():
				continue
			spawn_child.set_selectable(0, false)
			spawn_child.set_metadata(0, null)  # A wing is picked, not the ship.
			for wing in ship_wings:
				var wing_child = spawn_tree.create_item(spawn_child)
				wing_child.set_text(0, "%s (%d)" % [wing, ship_wings[wing]])
				wing_child.set_metadata(0, [system, point, wing])
	visible = true
	queue_sort()


func _on_faction_tree_item_selected() -> void:
	var selected = faction_tree.get_selected()
	var faction_name = selected.get_text(0)
	description_label.text = selected.get_metadata(0)
	emit_signal("request_faction", faction_name)


func _on_join_faction_button_pressed() -> void:
	var selected: TreeItem = spawn_tree.get_selected()
	var faction_item: TreeItem = faction_tree.get_selected()
	if selected == null or faction_item == null or selected.get_metadata(0) == null:
		return
	var at: Array = selected.get_metadata(0)
	request_spawn.emit(faction_item.get_text(0), at[0], at[1], at[2])


func _on_spawn_tree_item_selected() -> void:
	#TODO: on clicking the different spawnpoints, the camera switches views
	$JoinFactionButton.disabled = false
