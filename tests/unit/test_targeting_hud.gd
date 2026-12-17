extends GutTest
## Which targeting HUD (contact brackets, lead indicator) the local player gets:
## their console's, else their ship's, whose default is in Ship.tscn (owner,
## 2026-12-02: ships can override how the UI is presented).

const DEFAULT := "res://ui/hud/targeting_hud.tscn"

var galaxy: Galaxy
var system: System
var aircrew: Faction
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func after_each() -> void:
	LocalGameManager.player_id = _was_player


func _ship(id: StringName) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	return s


## The local player aboard [param ship].
func _player(ship: Ship) -> Character:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	c._player_pilot_id = 5
	LocalGameManager.player_id = 5
	return c


## A scene that isn't the default.
func _other_scene() -> PackedScene:
	var root := Control.new()
	root.name = "OtherTargeting"
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


func test_ships_inherit_the_default() -> void:
	for id: StringName in [&"b5:hyperion", &"b5:babylon_5"]:
		var ship: Ship = Content.instantiate(id)
		autofree(ship)
		assert_not_null(ship.targeting_hud_scene, id)
		if ship.targeting_hud_scene:
			assert_eq(ship.targeting_hud_scene.resource_path, DEFAULT, id)


func test_the_starfury_draws_on_its_window_from_the_pilots_camera() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	var window: SubViewport = fighter.get_node("SubViewportWindow")
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	var before := window.size
	cockpit.occupy(_player(fighter))
	galaxy.zone_view.view(system)
	cockpit.camera.current = true
	galaxy.hud.update_targeting()
	var hud := galaxy.hud.targeting
	hud.update()
	var on_glass := window.get_node_or_null("TargetingHud") as Control
	assert_not_null(on_glass)
	assert_true(on_glass.visible)
	assert_false(hud.get_node("OnScreen").visible)
	assert_true(on_glass.get_node("ContactBrackets").surface is GlassSurface)
	assert_false(hud.get_node("OnScreenFlight").visible, "the velocity bars are on the glass")
	(fighter.get_node("Consoles/Cockpit/Camera3DChase") as Camera3D).current = true
	fighter.linear_velocity = fighter.global_basis * Vector3(12, -5, -80)
	hud.update()
	assert_true(hud.get_node("OnScreenFlight").visible, "from the chase camera, on the game window")
	assert_almost_eq(hud.get_node("OnScreenFlight/Forward").current_velocity, 80, 1)
	assert_almost_eq(hud.get_node("OnScreenFlight/Sideways").current_velocity, 12, 1)
	assert_almost_eq(hud.get_node("OnScreenFlight/Vertical").current_velocity, -5, 1)
	assert_false(on_glass.visible, "the window can't be read from the chase camera")
	assert_true(hud.get_node("OnScreen").visible)
	LocalGameManager.player_id = -1  # Not flying it any more.
	galaxy.hud.update_targeting()
	await wait_process_frames(2)
	assert_null(window.get_node_or_null("TargetingHud"))
	assert_eq(window.size, before, "its small texture again")


func test_a_ship_with_the_default_shows_it_on_the_game_window() -> void:
	_player(_ship(&"b5:hyperion"))
	galaxy.hud.update_targeting()
	assert_not_null(galaxy.hud.targeting)
	assert_not_null(galaxy.hud.targeting.get_node_or_null("ContactBrackets"))
	assert_not_null(galaxy.hud.targeting.get_node_or_null("LeadIndicator"))
	assert_eq(galaxy.hud.targeting.get_index(), 0, "under the panels and menus")


func test_a_ship_overrides_the_default_and_a_console_its_ship() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	var of_ship := _other_scene()
	var of_console := _other_scene()
	fighter.targeting_hud_scene = of_ship
	var pilot := _player(fighter)
	assert_eq(HudLayer.targeting_scene_for(pilot), of_ship, "a passenger: the ship's")
	cockpit.occupy(pilot)
	assert_eq(HudLayer.targeting_scene_for(pilot), of_ship, "a console without its own: the ship's")
	cockpit.targeting_hud_scene = of_console
	assert_eq(HudLayer.targeting_scene_for(pilot), of_console)
	galaxy.hud.update_targeting()
	assert_eq(galaxy.hud.targeting.name, &"OtherTargeting")
	cockpit.targeting_hud_scene = null
	fighter.targeting_hud_scene = null
	galaxy.hud.update_targeting()
	assert_null(galaxy.hud.targeting, "a ship may have none")


func test_nobody_aboard_has_none() -> void:
	assert_null(HudLayer.targeting_scene_for(null))
	LocalGameManager.player_id = -1
	galaxy.hud.update_targeting()
	assert_null(galaxy.hud.targeting)


func test_the_starfury_hud_left_behind_on_another_ship_draws_nothing() -> void:
	# A lost Starfury's pilot comes aboard a carrier (respawn, or a jump): until
	# the HUD layer swaps it, the Starfury's HUD must not reach for a cockpit
	# window the carrier hasn't.
	var fighter := _ship(&"b5:aurora_starfury")
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	cockpit.occupy(_player(fighter))
	galaxy.hud.update_targeting()
	var hud := galaxy.hud.targeting
	var carrier := _ship(&"b5:hyperion")
	var helm := carrier.get_node("Consoles/Helm") as Console
	hud.use_glass(carrier, helm)
	assert_null(carrier.get_node_or_null("SubViewportWindow"))
	pass_test("no error")
