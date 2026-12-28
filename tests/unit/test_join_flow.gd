extends GutTest
## JoinFlow: the client-side faction and spawn picker, kept out of Galaxy so a
## world holds no UI (dedicated servers are headless). Galaxy only says when the
## player may pick (ready_to_spawn, replicator.snapshot_received) and passes answers on
## (spawn_points_received, resumed). Offline, this machine is the server: a
## host, whose factions are always ready.

var galaxy: Galaxy
var flow: JoinFlow


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	galaxy.factions = FactionRegistry.new()
	galaxy.factions.create("Earth Alliance", true)
	add_child_autofree(galaxy)
	flow = JoinFlow.new(galaxy)
	add_child_autofree(flow)


func test_the_galaxy_holds_no_join_ui() -> void:
	assert_null(galaxy.get_node_or_null("CanvasLayer"))
	var outside_hud := galaxy.find_children("*", "Control", true, false).filter(
			func(c: Node) -> bool: return not galaxy.hud.is_ancestor_of(c))
	assert_eq(outside_hud.size(), 0, "no UI in the world but the local player's HUD layer")


func test_the_menu_waits_until_the_player_may_pick() -> void:
	assert_false(flow.menu.visible, "hidden before the world is ready")
	galaxy.ready_to_spawn.emit()
	assert_true(flow.menu.visible, "a host has its factions at once")


func test_a_resumed_player_gets_no_menu() -> void:
	galaxy.ready_to_spawn.emit()
	galaxy.spawns.resumed.emit()
	assert_false(flow.menu.visible)


func test_a_host_gets_its_spawn_points_without_the_network() -> void:
	watch_signals(galaxy.spawns)
	galaxy.spawns.request_spawn_points("Earth Alliance")
	assert_signal_emitted_with_parameters(galaxy.spawns, "spawn_points_received", ["Earth Alliance", {}, {},
			{"note": "The Earth Alliance have no ship or station to start from now. Pick another faction.", "advanced": {}}])


func test_unknown_factions_get_no_spawn_points() -> void:
	watch_signals(galaxy.spawns)
	galaxy.spawns.request_spawn_points("Psi Corps")
	assert_signal_not_emitted(galaxy.spawns, "spawn_points_received")


## Picks the item of [param tree] whose text is [param text] (depth first).
func _select(tree: Tree, text: String) -> TreeItem:
	var item := tree.get_root()
	while item:
		if item.get_text(0) == text:
			item.select(0)
			return item
		item = item.get_next_in_tree()
	return null


func test_a_ships_wings_are_listed_under_it_to_pick_from() -> void:
	# PvE (owner, 2026-12-15): the spawn list is system > ship > wing, with each
	# wing's pilots counted; the player picks a wing, not the ship.
	var menu := flow.menu
	menu.build_faction_menu(galaxy.factions)
	_select(menu.faction_tree, "Earth Alliance")
	menu.show_spawn("Earth Alliance", {"ran": ["Babylon 5"]},
			{"ran": {"Babylon 5": {"Alpha Wing": 2, "Beta Wing": 1}}})
	var ship := _select(menu.spawn_tree, "Babylon 5")
	assert_not_null(ship)
	if ship == null:
		return
	assert_false(ship.is_selectable(0), "a wing must be picked")
	var wings := ship.get_children().map(func(i: TreeItem) -> String: return i.get_text(0))
	assert_eq(wings, ["Alpha Wing (2)", "Beta Wing (1)"])
	watch_signals(menu)
	_select(menu.spawn_tree, "Beta Wing (1)")
	menu._on_spawn_tree_item_selected()
	assert_false(menu.get_node("JoinFactionButton").disabled)
	menu._on_join_faction_button_pressed()
	assert_signal_emitted_with_parameters(menu, "request_spawn",
			["Earth Alliance", "ran", "Babylon 5", "Beta Wing"])


func test_a_ship_with_no_wings_to_pick_is_picked_itself() -> void:
	var menu := flow.menu
	menu.build_faction_menu(galaxy.factions)
	_select(menu.faction_tree, "Earth Alliance")
	menu.show_spawn("Earth Alliance", {"sol": ["EASS Hyperion"]}, {})
	assert_not_null(_select(menu.spawn_tree, "EASS Hyperion"))
	watch_signals(menu)
	menu._on_join_faction_button_pressed()
	assert_signal_emitted_with_parameters(menu, "request_spawn",
			["Earth Alliance", "sol", "EASS Hyperion", ""])
