extends GutTest
## Which targeting HUD (contact brackets, lead indicator) the local player gets:
## their console's, else their ship's, whose default is in Ship.tscn (owner,
## 2026-12-02: ships can override how the UI is presented).

const DEFAULT := "res://ui/hud/targeting_hud.tscn"

var galaxy: Galaxy
var system: System
var zeta: Faction
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	zeta = galaxy.factions.create("Zeta Wing", true, true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func after_each() -> void:
	LocalGameManager.player_id = _was_player


func _ship(id: StringName) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = zeta.faction_id
	return s


## The local player aboard [param ship].
func _player(ship: Ship) -> Character:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", zeta.faction_id, 0, galaxy.ids.next_pilot()))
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


func test_every_ship_inherits_the_default() -> void:
	for id: StringName in [&"b5:aurora_starfury", &"b5:hyperion", &"b5:babylon_5"]:
		var ship: Ship = Content.instantiate(id)
		autofree(ship)
		assert_not_null(ship.targeting_hud_scene, id)
		if ship.targeting_hud_scene:
			assert_eq(ship.targeting_hud_scene.resource_path, DEFAULT, id)


func test_the_starfury_cockpit_shows_the_default() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(_player(fighter))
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
