extends GutTest
## First-flight checklists (#99; owner, 2026-12-28): one per start, ticked by what the
## player does, in order, remembered on their computer.

var galaxy: Galaxy
var system: System
var side: Faction
var station: Ship
var steps: FirstSteps
var _was_player: int
var _was_config := {}


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	for key: String in [HelpProgress.SHOW_KEY, HelpProgress.USED_KEY, HelpProgress.STEPS_KEY]:
		_was_config[key] = PlayerConfig.get_config(HelpProgress.SECTION, key) \
				if PlayerConfig.has_section_key(HelpProgress.SECTION, key) else null
		PlayerConfig.erase_section_key(HelpProgress.SECTION, key)
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	side = galaxy.factions.create("Side", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	station = _ship(&"b5:hyperion")
	steps = galaxy.hud.help.steps
	galaxy.hud.help.progress.persist = false


func after_each() -> void:
	LocalGameManager.player_id = _was_player
	for key: String in _was_config:
		if _was_config[key] == null:
			PlayerConfig.erase_section_key(HelpProgress.SECTION, key)
		else:
			PlayerConfig.set_config(HelpProgress.SECTION, key, _was_config[key])


func _ship(id: StringName) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = side.faction_id
	return s


## Deck control clears [param who]'s ship to dock at [param carrier], as their client is told.
func _clear(who: Character, carrier: Ship) -> void:
	who.current_ship.comms.dock_status = {"state": "cleared", "carrier": carrier.ship_id}


## The player, aboard [param ship]: the same pilot each time, as after docking or a respawn.
func _aboard(ship: Ship) -> Character:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", side.faction_id, 1, 50))  # Peer 1: this machine.
	c._player_pilot_id = 5
	LocalGameManager.player_id = 5
	if not ship.is_capital:
		(ship.get_node("Consoles/Cockpit") as Console).occupy(c)
	return c


func _done() -> int:
	return galaxy.hud.help.progress.steps_done(side.first_steps)


func test_a_patrol_start_ticks_off_in_order() -> void:
	side.first_steps = &"patrol"
	steps.look(_aboard(station))
	assert_eq(_done(), 0)
	var fighter := _aboard(_ship(&"b5:aurora_starfury"))
	steps.look(fighter)
	assert_eq(_done(), 1, "launched")
	var board := galaxy.state.objectives
	var patrol := board.post(Objective.Type.PATROL, 0, side.faction_id, 1, {}, "Patrol")
	assert_eq(board.claim(patrol.id, fighter.pilot_id, side, galaxy.factions), "")
	steps.look(fighter)
	assert_eq(_done(), 2, "took a patrol")
	galaxy.purse.patrol = {"hits": 1}
	_clear(fighter, station)
	steps.look(fighter)
	assert_eq(_done(), 3, "reached a waypoint")
	steps.look(_aboard(station))
	assert_eq(_done(), 4, "docked")


func test_a_respawn_aboard_is_not_docking() -> void:
	side.first_steps = &"raid"
	steps.look(_aboard(station))
	var fighter := _aboard(_ship(&"b5:aurora_starfury"))
	steps.look(fighter)
	galaxy.hud.targets.select(station)
	steps.look(fighter)
	assert_eq(_done(), 2)
	steps.look(_aboard(station))
	assert_eq(_done(), 2, "shot down, and back aboard as the same pilot")


func test_another_world_starts_afresh() -> void:
	side.first_steps = &"raid"
	var fighter := _aboard(_ship(&"b5:aurora_starfury"))
	galaxy.hud.targets.select(station)
	_clear(fighter, station)
	steps.look(fighter)
	assert_eq(_done(), 2)
	galaxy.world_left.emit()
	steps.look(_aboard(station))
	assert_eq(_done(), 2, "the server was lost in flight")


func test_a_trader_buys_flies_elsewhere_and_sells() -> void:
	side.first_steps = &"trade"
	steps.look(_aboard(station))
	steps.traded(true)
	assert_eq(_done(), 0, "selling is the last step")
	steps.traded(false)
	assert_eq(_done(), 1)
	steps.look(_aboard(_ship(&"b5:aurora_starfury")))
	assert_eq(_done(), 1, "a fighter from the same list, their goods left behind")
	galaxy.purse.cargo = {&"b5:water": 5}
	var out := _aboard(_ship(&"b5:aurora_starfury"))
	_clear(out, station)
	steps.look(out)
	assert_eq(_done(), 2)
	steps.look(_aboard(station))
	assert_eq(_done(), 2, "back where they bought them")
	var other := _ship(&"b5:hyperion")
	out = _aboard(_ship(&"b5:aurora_starfury"))
	_clear(out, other)
	steps.look(out)
	steps.look(_aboard(other))
	assert_eq(_done(), 3)
	steps.traded(true)
	assert_eq(_done(), 4)


func test_the_trade_screen_says_what_was_done() -> void:
	var screen := galaxy.hud.get_node("TradeScreen") as TradeScreen
	var said := []
	screen.traded.connect(func(selling: bool) -> void: said.append(selling))
	screen._selling = true
	screen._on_answered("no room")
	assert_eq(said, [])
	screen._on_answered("")
	assert_eq(said, [true])


func test_the_panel_shows_the_list_then_drops_it_when_done() -> void:
	side.first_steps = &"raid"
	var panel := galaxy.hud.help
	_aboard(station)
	panel.update()
	assert_eq(Array(panel.lines()).slice(0, 4), ["First flight", "[ ] Launch a ship", "[ ] Target another ship",
			"[ ] Dock at your carrier or base"])
	for i in 3:
		panel.progress.step_done(&"raid")
	panel.update()
	assert_has(Array(panel.lines()), "[x] Launch a ship", "all ticked, for a moment")
	panel._clock += HelpPanel.STEPS_LINGER + 1.0
	panel.update()
	assert_does_not_have(Array(panel.lines()), "First flight")


func test_one_finished_before_is_not_shown_again() -> void:
	side.first_steps = &"raid"
	for i in 3:
		galaxy.hud.help.progress.step_done(&"raid")
	_aboard(station)
	galaxy.hud.help.update()
	assert_does_not_have(Array(galaxy.hud.help.lines()), "First flight")


func test_a_faction_without_one_has_none() -> void:
	_aboard(station)
	galaxy.hud.help.update()
	assert_does_not_have(Array(galaxy.hud.help.lines()), "First flight")


func test_it_is_remembered_and_starts_over_with_the_help() -> void:
	var saved := HelpProgress.new()
	saved.step_done(&"raid")
	assert_eq(HelpProgress.new().steps_done(&"raid"), 1)
	assert_eq(HelpProgress.new().steps_done(&"trade"), 0, "each start its own")
	HelpProgress.set_wanted(false)
	HelpProgress.set_wanted(true)
	assert_eq(HelpProgress.new().steps_done(&"raid"), 0)


func test_each_start_of_the_sandbox_has_a_list_and_clients_know_it() -> void:
	var registry := FactionRegistry.new()
	for f in (load(Content.path_of(&"b5:sandbox")) as Scenario).factions:
		assert_eq(f.first_steps != &"", f.track > 0, f.name)
		if f.track > 0:
			assert_has(FirstSteps.LISTS, f.first_steps)
			registry.create(f.name, true, false).first_steps = f.first_steps
	assert_eq(FactionRegistry.from_data(registry.to_data()).find_by_name("Raiders").first_steps, &"raid")


func test_a_real_clearance_and_docking_count() -> void:
	side.first_steps = &"raid"
	var fighter := _ship(&"b5:aurora_starfury")
	var me := _aboard(fighter)
	galaxy.hud.targets.select(station)
	station.deck.request_dock(fighter)
	station.deck.update(10)
	assert_eq(fighter.comms.dock_status.get("state"), "cleared")
	steps.look(me)
	assert_eq(_done(), 2)
	assert_true(DockingPolicy.bring_aboard(station, fighter))
	steps.look(galaxy.zones.player_character(5))
	assert_eq(_done(), 3)
