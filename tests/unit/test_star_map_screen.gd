extends GutTest
## The map of hyperspace (#109): its key, its views, picking a star and setting a course.

const Build := preload("res://tests/unit/build.gd")

var galaxy: Galaxy
var ran: System
var hyperspace: System
var ship: Ship
var screen: StarMapScreen
var charts: NavCharts
var _view_was: Variant
var _player_was: int


func before_each() -> void:
	_view_was = PlayerConfig.get_config(StarMapScreen.SECTION, StarMapScreen.KEY, "")
	PlayerConfig.set_config(StarMapScreen.SECTION, StarMapScreen.KEY, "")
	_player_was = LocalGameManager.player_id
	galaxy = Build.galaxy(self)
	var ea := galaxy.factions.create("Earth Alliance")
	ran = Build.system(galaxy, "Ran", Vector3.ZERO, true)
	Build.system(galaxy, "Sol", Vector3(-300000, 0, 0), true).claimed_by_id = ea.faction_id
	Build.system(galaxy, "Proxima", Vector3(-430000, 20000, 0), true)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	charts = galaxy.charts
	ship = Build.starfury(galaxy, ran, ea)
	LocalGameManager.player_id = Build.player(galaxy, ship, "Ivanova").get_player_id()
	charts.update()
	screen = galaxy.hud.star_map


func after_each() -> void:
	PlayerConfig.set_config(StarMapScreen.SECTION, StarMapScreen.KEY, _view_was)
	LocalGameManager.player_id = _player_was


func _id(title: String) -> int:
	return hyperspace.get_node("ships/%s Beacon" % title).ship_id


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		get_viewport().push_input(event)


func _pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		get_viewport().push_input(event)


func test_m_opens_and_closes_it_and_escape_closes_it() -> void:
	assert_false(screen.visible)
	_key(KEY_M)
	assert_true(screen.visible)
	_key(KEY_M)
	assert_false(screen.visible)
	_key(KEY_M)
	_key(KEY_ESCAPE)
	assert_false(screen.visible)


func test_m_is_the_maps_and_b_is_trades() -> void:
	var press := InputEventKey.new()
	press.physical_keycode = KEY_M
	assert_true(press.is_action(&"star_map"))
	assert_false(press.is_action(&"trade"))
	press.physical_keycode = KEY_B
	assert_true(press.is_action(&"trade"))
	assert_eq(ControllerDefaults.GAMEPAD[&"star_map"], [JOY_BUTTON_BACK])


func test_it_starts_compressed_and_remembers_the_last_view() -> void:
	assert_eq(screen.view, StarMapLayout.View.COMPRESSED)
	screen.open()
	screen._tabs[StarMapLayout.View.TRANSIT].pressed.emit()
	assert_eq(screen.view, StarMapLayout.View.TRANSIT)
	assert_eq(StarMapScreen.saved_view(), StarMapLayout.View.TRANSIT)
	assert_eq(screen._tabs.keys().filter(func(v: int) -> bool: return screen._tabs[v].button_pressed),
			[StarMapLayout.View.TRANSIT], "only that tab is down")
	_key(KEY_T)
	assert_eq(StarMapScreen.saved_view(), StarMapLayout.View.COMPRESSED, "the target keys go round")
	PlayerConfig.set_config(StarMapScreen.SECTION, StarMapScreen.KEY, "from a later version")
	assert_eq(StarMapScreen.saved_view(), StarMapLayout.View.COMPRESSED)


func test_every_view_keeps_all_stars_on_the_map() -> void:
	screen.open()
	for view: int in StarMapLayout.View.values():
		screen.show_view(view)
		assert_eq(screen._at.size(), 3)
		for id in screen._at:
			assert_true(Rect2(Vector2.ZERO, StarMapScreen.MAP_SIZE).grow(-20.0).has_point(screen._at[id]))


func test_picking_a_star_shows_the_way_and_picking_it_again_sets_the_course() -> void:
	screen.open()
	screen._stars[_id("Proxima")].pressed.emit()
	assert_eq(screen._name.text, "Proxima")
	assert_eq(screen._way.text, "1. Sol, 3:20 min\n2. Proxima, 1:28 min\nIn all 4:48 min")
	assert_eq(charts.course, 0)
	screen._stars[_id("Proxima")].pressed.emit()
	assert_eq(charts.course, _id("Proxima"))
	assert_eq(screen._set.text, "Clear course")
	screen._set.pressed.emit()
	assert_eq(charts.course, 0)


func test_it_says_who_claims_a_star_and_what_is_unknown() -> void:
	screen.open()
	screen.pick(_id("Sol"))
	assert_eq(screen._about.text, "Earth Alliance")
	screen.pick(_id("Ran"))
	assert_eq(screen._about.text, "Neutral space\nYou are here.")
	charts.unexplored[galaxy.factions.find_by_name("Earth Alliance").faction_id] = {"Sol": true, "Proxima": true}
	charts.update()
	screen.pick(_id("Sol"))
	assert_eq(screen._name.text, "Uncharted")
	assert_false("Earth" in screen._about.text)
	assert_eq(screen._stars.size(), 2, "Proxima is off the chart")


func test_it_changes_with_the_world_while_open() -> void:
	screen.open()
	screen.pick(_id("Sol"))
	(galaxy.zones.get_system("Sol").get_node("ships/Gate") as Node).free()
	charts.update()
	assert_eq(screen._about.text, "Earth Alliance\nNo jump gate: no way out here.")


func test_lost_in_hyperspace_it_shows_no_way() -> void:
	var out_there := Build.starfury(galaxy, hyperspace, null, Vector3(-100000, 9000, 0))
	out_there.beam.sense()
	charts.chart.here = 0
	assert_eq(charts.route_from(out_there, _id("Sol")).size(), 0)
	assert_eq(StarMapScreen.way_text(charts, _id("Sol"), PackedInt64Array()),
			"No signal: the pilot sees the way on a beam or near a beacon.")


func test_a_pad_works_the_map_and_not_the_ship_but_keys_still_fly() -> void:
	var inputs := InputSynchronizer.new()
	autofree(inputs)
	var fly := func() -> Array:
		inputs.rotation_throttle = Vector3.ONE
		inputs.throttle = Vector3.ONE
		inputs.fire_primary = true
		screen.apply_to(inputs)
		return [inputs.rotation_throttle, inputs.throttle, inputs.fire_primary]
	screen.open(false)
	assert_eq(fly.call(), [Vector3.ONE, Vector3.ONE, true])
	assert_null(get_viewport().gui_get_focus_owner(), "Space stays with the guns")
	screen.close()
	screen.open(true)
	assert_eq(fly.call(), [Vector3.ZERO, Vector3(0, 0, 1), false])
	assert_true(get_viewport().gui_get_focus_owner() in screen._stars.values())
	_pad(JOY_BUTTON_B)
	assert_false(screen.visible)


func test_the_waypoint_is_on_both_the_window_and_the_starfurys_glass() -> void:
	var hud: Control = autofree(load("res://ui/hud/targeting_hud.tscn").instantiate())
	assert_not_null(hud.get_node_or_null("CourseMarker") as CourseMarker)
	assert_eq(CourseMarker.text_for(charts, PackedInt64Array([_id("Sol"), _id("Proxima")])), "Next: Sol, 1 more to Proxima")
	assert_eq(CourseMarker.text_for(charts, PackedInt64Array([_id("Proxima")])), "Course: Proxima")


func test_a_name_keeps_clear_of_the_beams() -> void:
	var star := Vector2(300, 200)
	var size := Vector2(90, 32)
	assert_eq(StarMapScreen.name_box(star, size, []).get_center().x, star.x)
	var down: Array[PackedVector2Array] = [PackedVector2Array([star, Vector2(300, 400)])]
	assert_gt(StarMapScreen.name_box(star, size, down).position.x, star.x, "beside it")
	assert_true(Rect2(Vector2.ZERO, StarMapScreen.MAP_SIZE).encloses(StarMapScreen.name_box(Vector2(300, 510), size, [])))


func test_in_hyperspace_only_who_flies_the_ship_sees_the_way() -> void:
	var out_there := Build.starfury(galaxy, hyperspace, galaxy.factions.find_by_name("Earth Alliance"), Vector3(-100000, 0, 0))
	var pilot := Build.player(galaxy, out_there, "Garibaldi")
	LocalGameManager.player_id = pilot.get_player_id()
	out_there.beam.sense()
	charts.chart.here = 0
	screen.open()
	screen.pick(_id("Proxima"))
	assert_eq(screen._route, PackedInt64Array([_id("Sol"), _id("Proxima")]))
	pilot.current_console.vacate(pilot)
	screen.pick(_id("Proxima"))
	assert_eq(screen._route.size(), 0)
