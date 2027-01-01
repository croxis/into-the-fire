extends GutTest
## Where the ready room's Launch button and ship picker sit (ui/capital/capital_ui.tscn): on
## screen and clear of the other panels a crew member aboard a capital ship or
## station sees. Laid out in a 1920x1080 viewport of its own, with the
## Hyperion's consoles, the longest console list there is.

const SCREEN := Vector2i(1920, 1080)

var galaxy: Galaxy
var system: System
var ea: Faction
var hyperion: Ship
var hud: HudLayer


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	hyperion = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = ea.faction_id
	var screen := SubViewport.new()
	screen.size = SCREEN
	add_child_autofree(screen)
	hud = HudLayer.new()
	screen.add_child(hud)


func test_the_launch_button_is_clear_of_the_other_panels() -> void:
	var me := hyperion.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, galaxy.ids.next_pilot()))
	var room := hyperion.ready_room()
	hud.show_console(room, room.hud_scene)
	var consoles := hud.find_child("ConsolePanel", true, false) as ConsolePanel
	consoles.refresh(me)
	me.wing_carrier_id = hyperion.ship_id  # Based here, so offered its patrol.
	var objectives := hud.get_node("ObjectivesPanel") as ObjectivesPanel
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, 99, hyperion, 3, 20000.0)
	objectives.refresh(galaxy.state.objectives, me, galaxy.factions)
	await wait_process_frames(2)  # Laid out.

	var button := hud.console_hud.find_child("Launch", true, false) as Button
	var rect := button.get_global_rect()
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(rect), "on screen: %s" % rect)
	assert_gt(consoles.get_child_count(), 1, "the console list is up")
	assert_false(rect.intersects(consoles.get_global_rect()),
			"clear of the console list: %s, %s" % [rect, consoles.get_global_rect()])
	assert_gt(objectives.get_child_count(), 0, "the objectives are up")
	assert_false(rect.intersects(objectives.get_global_rect()),
			"clear of the objectives: %s, %s" % [rect, objectives.get_global_rect()])
	# The centred lines and the comms menu hang from the top edge.
	assert_gt(rect.position.y, SCREEN.y / 2.0, "below the middle")
	# With the ship picker beside it (hangars #46), the two are centred together.
	var whole := (hud.console_hud as Control).get_global_rect()
	assert_almost_eq(whole.get_center().x, SCREEN.x / 2.0, 1.0, "centred")
	var picker := hud.console_hud.find_child("Ships", true, false) as Control
	assert_not_null(picker, "the ready room's ship picker")
	var list := picker.get_global_rect()
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(list), "the picker on screen: %s" % list)
	assert_false(list.intersects(consoles.get_global_rect()), "the picker clear of the console list")
	assert_false(list.intersects(objectives.get_global_rect()), "the picker clear of the objectives")


func test_the_ship_vendor_is_on_screen_and_clear_of_the_other_panels() -> void:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_ship(b5)
	b5.faction_id = ea.faction_id
	var me := b5.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, galaxy.ids.next_pilot()))
	var vendor := b5.get_node("Consoles/ShipVendor") as Console
	hud.show_console(vendor, vendor.hud_scene)
	var consoles := hud.find_child("ConsolePanel", true, false) as ConsolePanel
	consoles.refresh(me)
	await wait_process_frames(2)  # Laid out.
	var rect := (hud.console_hud as Control).get_global_rect()
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(rect), "on screen: %s" % rect)
	assert_gt(rect.position.y, SCREEN.y / 2.0, "below the middle")
	assert_almost_eq(rect.get_center().x, SCREEN.x / 2.0, 1.0, "centred")
	assert_false(rect.intersects(consoles.get_global_rect()), "clear of the console list")


func test_the_console_list_and_access_panel_never_overlap() -> void:
	# Owner's screenshot, 2026-12-22: both were drawn at the top-left corner,
	# one over the other (set_anchors_preset kept their (0, 0) rectangles).
	var me := hyperion.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, galaxy.ids.next_pilot()))
	var consoles := hud.find_child("ConsolePanel", true, false) as ConsolePanel
	consoles.refresh(me)
	var access := hud.find_child("AccessPanel", true, false) as AccessPanel
	var line := Label.new()
	line.text = "Captain: Cmdr Jeffrey Sinclair  -  anyone in the faction"
	access.add_child(line)
	access.visible = true
	await wait_process_frames(2)  # Laid out.
	var a := consoles.get_global_rect()
	var b := access.get_global_rect()
	assert_gt(consoles.get_child_count(), 1, "the console list is up")
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(a), "the console list on screen: %s" % a)
	assert_true(Rect2(Vector2.ZERO, SCREEN).encloses(b), "the access panel on screen: %s" % b)
	assert_false(a.intersects(b), "apart: %s, %s" % [a, b])
	assert_gt(a.position.x, 0.0, "in from the left edge")
	assert_gt(a.position.y, 0.0, "in from the top edge")
