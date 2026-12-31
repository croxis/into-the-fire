extends GutTest
## Help for new players (#99): the panel shows the controls useful at the moment, a hint
## goes once used a few times, and "Show Help" turns it all off.

const M := HelpTopics.Moment

var galaxy: Galaxy
var system: System
var aircrew: Faction
var fighter: Ship
var pilot: Character
var panel: HelpPanel
var _was_player: int
var _was_config := {}


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	for key: String in [HelpProgress.SHOW_KEY, HelpProgress.USED_KEY]:
		_was_config[key] = PlayerConfig.get_config(HelpProgress.SECTION, key) \
				if PlayerConfig.has_section_key(HelpProgress.SECTION, key) else null
		PlayerConfig.erase_section_key(HelpProgress.SECTION, key)
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	fighter = _ship(&"b5:aurora_starfury")
	pilot = _player(fighter)
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	panel = galaxy.hud.help
	panel.progress.persist = false
	panel.pad_layout = ControllerLayouts.XBOX


func after_each() -> void:
	LocalGameManager.player_id = _was_player
	for key: String in _was_config:
		if _was_config[key] == null:
			PlayerConfig.erase_section_key(HelpProgress.SECTION, key)
		else:
			PlayerConfig.set_config(HelpProgress.SECTION, key, _was_config[key])


func _ship(id: StringName, faction := aircrew) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = faction.faction_id
	return s


func _player(ship: Ship) -> Character:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	c._player_pilot_id = 5
	LocalGameManager.player_id = 5
	return c


func _moment() -> M:
	return HelpTopics.moment_of(galaxy.zones.player_character(5), galaxy)


# --- Which moment ---

func test_flying_shows_the_basic_controls_with_the_keys_bound() -> void:
	panel.update()
	assert_true(panel.visible)
	assert_eq(Array(panel.lines()), ["Flying", "W A S D: Turn", "Shift: Thrust forward", "Ctrl: Thrust back",
			"]: Autobreak: stop for me", "T: Target the next ship"])


func test_a_hostile_target_shows_the_guns() -> void:
	var raiders := galaxy.factions.create("Raiders", true, false)
	galaxy.factions.set_score(aircrew, raiders, -30)
	galaxy.hud.targets.select(_ship(&"b5:aurora_starfury", raiders))
	assert_eq(_moment(), M.HOSTILE)
	panel.update()
	assert_has(Array(panel.lines()), "Space: Fire")


func test_a_carrier_of_ours_shows_how_to_ask_to_dock() -> void:
	galaxy.hud.targets.select(_ship(&"b5:hyperion"))
	assert_eq(_moment(), M.DOCKING)
	panel.update()
	assert_eq(Array(panel.lines()), ["Docking", "C: Comms: request docking"])


func test_a_finished_patrol_shows_how_to_dock_however_much_they_have_flown() -> void:
	panel.progress.used(&"target", true)
	panel.progress.used(&"dock", true)
	galaxy.purse.must_dock = true
	assert_eq(_moment(), M.PATROL_OVER)
	panel.update()
	assert_eq(Array(panel.lines()), ["Patrol over: dock", "Target your carrier or base, then ask",
			"it by comms to let you dock.", "T: Target the next ship", "C: Comms: request docking"])
	galaxy.hud.targets.select(_ship(&"b5:hyperion"))
	assert_eq(_moment(), M.PATROL_OVER, "still, with the carrier targeted")


func test_once_cleared_it_says_to_fly_into_the_bay() -> void:
	galaxy.purse.must_dock = true
	fighter.comms.dock_status = {"state": "cleared", "carrier": _ship(&"b5:hyperion").ship_id}
	assert_eq(_moment(), M.CLEARED)
	panel.update()
	assert_has(Array(panel.lines()), "Fly slowly into the bay marked")


## C on the carrier now would cancel the request (CommsMenu).
func test_waiting_for_a_bay_it_does_not_say_to_ask_again() -> void:
	galaxy.purse.must_dock = true
	var hyperion := _ship(&"b5:hyperion")
	fighter.comms.dock_status = {"state": "waiting", "carrier": hyperion.ship_id}
	galaxy.hud.targets.select(hyperion)
	assert_eq(_moment(), M.WAITING)
	panel.update()
	assert_eq(Array(panel.lines()), ["Waiting to dock", "Wait for a free bay."])


func test_a_clearance_from_a_lost_carrier_is_forgotten() -> void:
	galaxy.purse.must_dock = true
	fighter.comms.dock_status = {"state": "cleared", "carrier": 9999}
	assert_eq(_moment(), M.PATROL_OVER)


func test_a_hostile_still_shows_the_guns_after_a_patrol() -> void:
	var raiders := galaxy.factions.create("Raiders", true, false)
	galaxy.factions.set_score(aircrew, raiders, -30)
	galaxy.purse.must_dock = true
	galaxy.hud.targets.select(_ship(&"b5:aurora_starfury", raiders))
	assert_eq(_moment(), M.HOSTILE)


func test_aboard_a_carrier_it_leads_to_the_launch_button() -> void:
	var hyperion := _ship(&"b5:hyperion")
	pilot._player_pilot_id = 0
	var c := _player(hyperion)
	assert_eq(_moment(), M.ABOARD)
	hyperion.ready_room().occupy(c)
	assert_eq(_moment(), M.READY_ROOM)
	c.current_console.vacate(c)
	(hyperion.get_node("Consoles/Turret1") as Console).occupy(c)
	assert_eq(_moment(), M.NONE, "busy at a turret: left alone")


func test_nobody_to_help_shows_nothing() -> void:
	LocalGameManager.player_id = 77
	panel.update()
	assert_false(panel.visible)


# --- The device ---

func test_a_pad_button_changes_the_hints_and_a_key_changes_them_back() -> void:
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	panel._input(button)
	panel.update()
	assert_has(Array(panel.lines()), "Left stick: Turn")
	panel._input(InputEventKey.new())
	panel.update()
	assert_has(Array(panel.lines()), "W A S D: Turn")


func test_a_first_trigger_pull_and_a_slow_push_are_use() -> void:
	var axis := InputEventJoypadMotion.new()
	axis.axis = JOY_AXIS_TRIGGER_RIGHT
	axis.axis_value = 1.0
	panel._input(axis)
	assert_eq(panel.device, 0, "in one jump")
	panel.device = InputHints.KEYBOARD
	axis.axis = JOY_AXIS_LEFT_X
	for value: float in [0.2, 0.45, 0.7]:
		axis.axis_value = value
		panel._input(axis)
	assert_eq(panel.device, 0)


func test_a_throttle_lever_jittering_at_its_end_is_not_use() -> void:
	panel.pad_layout = ControllerLayouts.STICK
	var lever := InputEventJoypadMotion.new()
	lever.axis = JOY_AXIS_RIGHT_X
	for value: float in [1.0, 0.98, 1.0]:
		lever.axis_value = value
		panel._input(lever)
	assert_eq(panel.device, InputHints.KEYBOARD)
	lever.axis_value = 0.6
	panel._input(lever)
	assert_eq(panel.device, 0, "moved")


func test_what_a_pad_has_no_button_for_shows_its_key() -> void:
	var events := InputMap.action_get_events(&"autobreak_toggle")
	for event in events:
		if event is InputEventJoypadButton:
			InputMap.action_erase_event(&"autobreak_toggle", event)
	panel.device = 0
	panel.update()
	assert_has(Array(panel.lines()), "]: Autobreak: stop for me")
	InputMap.action_erase_events(&"autobreak_toggle")
	for event in events:
		InputMap.action_add_event(&"autobreak_toggle", event)


# --- Going away ---

func test_a_control_used_three_times_goes() -> void:
	panel.update()
	for i in HelpProgress.USES:
		assert_has(Array(panel.lines()), "Shift: Thrust forward")
		panel._clock += HelpPanel.USE_GAP
		panel.use(&"forward")
		panel.update()
	assert_does_not_have(Array(panel.lines()), "Shift: Thrust forward")
	assert_has(Array(panel.lines()), "Ctrl: Thrust back", "the others stay")


func test_quick_taps_are_one_use() -> void:
	panel.update()
	for i in 10:
		panel.use(&"forward")
	panel.update()
	assert_has(Array(panel.lines()), "Shift: Thrust forward")


func test_only_leaving_in_another_ship_is_a_launch() -> void:
	for i in HelpProgress.USES:
		panel._note_moment(M.READY_ROOM, 1)
		panel._note_moment(M.FLYING, 1)
	assert_false(panel.progress.knows(&"launch"), "took the carrier's own helm")
	for i in HelpProgress.USES:
		assert_false(panel.progress.knows(&"launch"))
		panel._note_moment(M.READY_ROOM, 1)
		panel._note_moment(M.NONE, 2)  # Spawned in the fighter, not seated yet.
		panel._note_moment(M.FLYING, 2)
		panel._note_moment(M.HOSTILE, 2)
	assert_true(panel.progress.knows(&"launch"))


func test_one_trip_through_hyperspace_survived_is_enough() -> void:
	panel._note_moment(M.HYPERSPACE, 2)
	panel._note_moment(M.NONE, 0)
	panel._note_moment(M.READY_ROOM, 1)
	panel._note_moment(M.FLYING, 3)
	assert_false(panel.progress.knows(&"hyperspace"), "lost there")
	panel._note_moment(M.HYPERSPACE, 3)
	panel._note_moment(M.NONE, 3)
	panel._note_moment(M.FLYING, 3)
	assert_true(panel.progress.knows(&"hyperspace"))


func test_c_while_thrusting_opens_no_comms_so_it_is_no_use() -> void:
	assert_false(HelpPanel.counts(&"dock", true))
	assert_true(HelpPanel.counts(&"dock", false))
	assert_true(HelpPanel.counts(&"turn", true))


func test_hyperspace_says_what_killed_new_players() -> void:
	var said: String = " ".join(HelpTopics.content(M.HYPERSPACE, panel.progress, InputHints.KEYBOARD, ControllerLayouts.XBOX).words)
	assert_string_contains(said, "no speed shown")
	assert_string_contains(said, "sides of a vortex")


# --- The option ---

func test_show_help_off_hides_it_and_on_starts_over() -> void:
	var saved := HelpProgress.new()
	saved.used(&"turn", true)
	assert_true(HelpProgress.new().knows(&"turn"), "kept")
	HelpProgress.set_wanted(false)
	panel.update()
	assert_false(panel.visible)
	HelpProgress.set_wanted(true)
	panel.update()
	assert_true(panel.visible)
	assert_false(HelpProgress.new().knows(&"turn"), "starts over")


func test_the_options_menu_has_the_switch() -> void:
	var menu: Control = preload("res://ui/main_menu/main_menu.tscn").instantiate()
	autofree(menu)
	var button := menu.find_child("CheckButtonShowHelp", true, false) as CheckButton
	assert_not_null(button)
	assert_true(button.toggled.is_connected(menu._on_check_button_show_help_toggled))
	menu._on_check_button_show_help_toggled(false)
	assert_false(HelpProgress.wanted())


func test_a_test_player_does_not_use_up_the_players_help() -> void:
	panel.progress.persist = true
	var options := LaunchOptions.new()
	options.gun = true
	var run := TestPlayerRun.for_options(options, galaxy)
	add_child_autofree(run)
	assert_false(panel.progress.persist)
