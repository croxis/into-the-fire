extends GutTest
## The screens inside a Starfury's cockpit run only in the ship the local player
## is aboard (owner, 2026-12-26: 23 fighters' displays cost a Steam Deck 9 fps).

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


func _fighter() -> Ship:
	var s: Ship = Content.instantiate(&"b5:aurora_starfury")
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	return s


## The local player aboard [param ship], as player [param id].
func _player(ship: Ship, id: int) -> void:
	var c := ship.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	c._player_pilot_id = id
	LocalGameManager.player_id = id


func _assert_running(ship: Ship, running: bool, why: String) -> void:
	for path: String in ["SubViewportWindow", "SubViewportCenter"]:
		var screen: SubViewport = ship.get_node(path)
		assert_eq(screen.can_process(), running, "%s: %s's scripts" % [why, path])
		var drawn := screen.render_target_update_mode in [
				SubViewport.UPDATE_ALWAYS, SubViewport.UPDATE_WHEN_VISIBLE]
		assert_eq(drawn, running, "%s: %s drawn" % [why, path])


func test_only_the_ship_the_player_is_aboard_runs_its_displays() -> void:
	var mine := _fighter()
	var other := _fighter()
	_assert_running(mine, false, "nobody aboard yet")
	_player(mine, 5)
	galaxy.hud.update_targeting()
	_assert_running(mine, true, "mine")
	_assert_running(other, false, "another's")


func test_displays_follow_the_player_to_another_ship_and_stop_without_one() -> void:
	var first := _fighter()
	var second := _fighter()
	_player(first, 5)
	galaxy.hud.update_targeting()
	_player(second, 6)
	galaxy.hud.update_targeting()
	_assert_running(first, false, "left")
	_assert_running(second, true, "boarded")
	LocalGameManager.player_id = -1
	galaxy.hud.update_targeting()
	_assert_running(second, false, "no player")


func test_a_lost_ship_does_not_stop_the_next_ones_displays() -> void:
	var first := _fighter()
	_player(first, 5)
	galaxy.hud.update_targeting()
	first.free()
	var second := _fighter()
	_player(second, 6)
	galaxy.hud.update_targeting()
	_assert_running(second, true, "the next ship")


func test_a_stopped_display_keeps_a_picture() -> void:
	# Never drawn, its texture has nothing in it: the glass would look wrong from outside.
	var other := _fighter()
	for path: String in ["SubViewportWindow", "SubViewportCenter"]:
		assert_eq((other.get_node(path) as SubViewport).render_target_update_mode, SubViewport.UPDATE_ONCE, path)


func test_the_glass_velocity_is_worked_out_only_where_it_shows() -> void:
	var mine := _fighter()
	var other := _fighter()
	_player(mine, 5)
	galaxy.hud.update_targeting()
	for ship: Ship in [mine, other]:
		ship.linear_velocity = ship.global_basis * Vector3(0, 0, -80)
		ship.get_node("AuoraStarfuryWindow")._process(0.0)
	assert_almost_eq(mine.get_node("SubViewportWindow/window_ui/Velocity").current_velocity, 80, 1)
	assert_eq(other.get_node("SubViewportWindow/window_ui/Velocity").current_velocity, 0)


func test_the_glass_velocity_is_along_the_ships_axes_whoever_updates_last() -> void:
	# Two scripts set it, one along the world's axes: the bars were redrawn twice a frame.
	var ship := _fighter()
	_player(ship, 5)
	galaxy.hud.update_targeting()
	ship.rotate_y(PI / 2.0)
	ship.linear_velocity = ship.global_basis * Vector3(0, 0, -80)
	ship.get_node("AuoraStarfuryWindow")._process(0.0)
	var ui := ship.get_node("SubViewportWindow/window_ui")
	ui._process(0.0)
	assert_almost_eq(ui.get_node("Velocity").current_velocity, 80, 1)
	assert_almost_eq(ui.get_node("X_Velocity").current_velocity, 0, 1)
