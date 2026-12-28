extends GutTest
## The radial menu (#99; owner, 2026-12-28): hold the button, point with the stick or
## D-pad, let go to pick. Comms on the upper half, ship controls on the lower.

const P := RadialMenu.Place

var galaxy: Galaxy
var system: System
var aircrew: Faction
var fighter: Ship
var pilot: Character
var menu: RadialMenu
var said: Array = []
var _was_player: int


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	fighter = _ship(&"b5:aurora_starfury")
	pilot = fighter.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	LocalGameManager.player_id = 5
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	menu = galaxy.hud.radial
	said = []
	var comms := galaxy.hud.get_node("CommsMenu") as CommsMenu
	comms.option_chosen.disconnect(comms._send)
	comms.option_chosen.connect(func(action: String, target: SpaceObject) -> void: said.append([action, target]))
	galaxy.hud.help.progress.persist = false


func after_each() -> void:
	LocalGameManager.player_id = _was_player


func _ship(id: StringName) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	return s


func _pick(direction: Vector2) -> void:
	menu.open(0)
	menu.point(direction, 0.01)
	menu.release()


## The input the pilot sends after the menu had its say.
func _inputs() -> InputSynchronizer:
	var inputs := InputSynchronizer.new()
	autofree(inputs)
	inputs.rotation_throttle = Vector3(1, -1, 1)
	inputs.throttle = Vector3(1, 1, -1)
	menu.apply_to(inputs)
	return inputs


func test_directions_point_at_places() -> void:
	assert_eq(RadialMenu.place_of(Vector2.UP), P.UP)
	assert_eq(RadialMenu.place_of(Vector2(1, -1)), P.UP_RIGHT)
	assert_eq(RadialMenu.place_of(Vector2(1, 1)), P.DOWN_RIGHT)
	assert_eq(RadialMenu.place_of(Vector2.DOWN), P.DOWN)
	assert_eq(RadialMenu.place_of(Vector2(-1, 1)), P.DOWN_LEFT)
	assert_eq(RadialMenu.place_of(Vector2(-1, -1)), P.UP_LEFT)
	assert_eq(RadialMenu.place_of(Vector2.RIGHT), P.UP_RIGHT, "a D-pad's sides are the upper half's")
	assert_eq(RadialMenu.place_of(Vector2.LEFT), P.UP_LEFT)


func test_down_is_autobreak_once() -> void:
	_pick(Vector2.DOWN)
	assert_true(_inputs().autobreak_toggle)
	assert_false(_inputs().autobreak_toggle, "one press")


func test_autospin_and_aim_are_beside_it() -> void:
	_pick(Vector2(-1, 1))
	assert_true(_inputs().autospin_toggle)
	galaxy.hud.targets.select(_ship(&"b5:hyperion"))
	_pick(Vector2(1, 1))
	assert_not_null(galaxy.hud.targets.subsystem())


func test_up_asks_a_carrier_to_dock_and_beside_it_for_an_escort() -> void:
	var hyperion := _ship(&"b5:hyperion")
	galaxy.hud.targets.select(hyperion)
	_pick(Vector2.UP)
	assert_eq(said, [["request_docking", hyperion]])
	_pick(Vector2(1, -1))
	assert_eq(said[-1], ["request_escort", hyperion])


func test_nothing_is_chosen_at_first_and_the_middle_cancels() -> void:
	_pick(Vector2.DOWN)
	_inputs()
	menu.open(0)
	assert_eq(menu.chosen_place, -1, "not the last one picked")
	menu.point(Vector2.DOWN, 0.01)
	menu.point(Vector2.ZERO, RadialMenu.LINGER + 0.05)
	menu.release()
	assert_false(_inputs().autobreak_toggle)


func test_a_stick_springing_back_as_the_button_goes_still_picks() -> void:
	menu.open(0)
	menu.point(Vector2.DOWN, 0.01)
	menu.point(Vector2.ZERO, RadialMenu.LINGER * 0.5)
	menu.release()
	assert_true(_inputs().autobreak_toggle)


func test_the_pointing_stick_does_not_steer_but_the_ship_flies_on() -> void:
	menu.open(0)
	var inputs := _inputs()
	assert_eq(inputs.rotation_throttle, Vector3.ZERO, "no turn, no roll")
	assert_eq(inputs.throttle, Vector3(0, 0, -1), "thrust stays; the D-pad's slides don't")
	menu.release()
	assert_eq(_inputs().rotation_throttle, Vector3.ZERO, "a moment to let the stick go")
	menu.settle(RadialMenu.SETTLE + 0.01)
	assert_ne(_inputs().rotation_throttle, Vector3.ZERO)


func test_a_passenger_has_no_flight_controls() -> void:
	pilot.current_console.vacate(pilot)
	_pick(Vector2.DOWN)
	assert_false(_inputs().autobreak_toggle)


func test_no_target_has_nothing_to_say() -> void:
	_pick(Vector2.UP)
	assert_eq(said, [])


func test_only_a_controller_opens_it() -> void:
	InputMap.action_add_event(&"radial_menu", _key())
	menu._unhandled_input(_key())
	assert_false(menu.visible)
	InputMap.load_from_project_settings()


func _key() -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = KEY_F13
	key.pressed = true
	return key


func test_picking_counts_as_using_the_hint() -> void:
	ControllerDefaults.apply({0: "Xbox"}, [])
	var help := galaxy.hud.help
	help.pad_layout = ControllerLayouts.XBOX
	help.device = 0
	help.update()
	assert_has(Array(help.lines()), "Y: Hold, point down: autobreak")
	for i in HelpProgress.USES:
		help._clock += HelpPanel.USE_GAP + 1.0
		_pick(Vector2.DOWN)
	help.update()
	assert_does_not_have(Array(help.lines()), "Y: Hold, point down: autobreak")
	InputMap.load_from_project_settings()


func test_a_target_gone_at_the_last_moment_is_not_spoken_to() -> void:
	galaxy.hud.targets.select(_ship(&"b5:hyperion"))
	menu.open(0)
	menu.point(Vector2.UP, 0.01)
	galaxy.hud.targets.select(null)
	menu.release()
	assert_eq(said, [])


func test_the_pad_unplugged_picks_nothing() -> void:
	menu.open(0)
	menu.point(Vector2.DOWN, 0.01)
	menu.cancel()
	assert_false(menu.visible)
	assert_false(_inputs().autobreak_toggle)


func test_it_stays_shut_behind_the_main_menu_and_without_a_character() -> void:
	assert_true(menu.can_open())
	var main_menu := Control.new()
	main_menu.add_to_group(RadialMenu.MENU_GROUP)
	add_child_autofree(main_menu)
	assert_false(menu.can_open())
	main_menu.hide()
	assert_true(menu.can_open())
	LocalGameManager.player_id = 77
	assert_false(menu.can_open())
