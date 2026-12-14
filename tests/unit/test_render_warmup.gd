extends GutTest
## The title screen's render warm-up (RenderWarmup) draws every ship once in
## the window, so a client's first look at a station doesn't cost a ~670 ms
## frame, and then gives the window back as it was.


func test_the_warmup_gives_the_window_back() -> void:
	var window := get_viewport()
	var world := window.world_3d
	var warmup := RenderWarmup.new()
	add_child_autofree(warmup)
	await wait_until(func() -> bool: return Content.ships_preloaded(), 30.0)
	watch_signals(warmup)
	await wait_for_signal(warmup.finished, 5.0)
	assert_signal_emitted(warmup, "finished")
	assert_eq(window.world_3d, world, "its own world again")
	await wait_physics_frames(1)
	assert_eq(warmup.get_child_count(), 0, "the copy of the system, the camera and the cover are gone")


func test_the_warmup_draws_in_ran() -> void:
	# The system players see: its sun's shadows and its sky need pipelines of
	# their own (test_system, which it used, is retired).
	var warmup := RenderWarmup.new()
	add_child_autofree(warmup)
	await wait_until(func() -> bool: return warmup._zone != null, 30.0)
	assert_not_null(warmup._zone)
	if warmup._zone:
		assert_eq(warmup._zone.scene_file_path, ResourceUID.ensure_path(Content.path_of(&"b5:ran")))
	await wait_for_signal(warmup.finished, 5.0)


func test_graphics_settings_apply_from_the_start() -> void:
	# Not only when a client joins: the warm-up must build pipelines for the
	# settings the game draws with (MSAA changes them all), and hosts never join.
	var window := get_viewport()
	var before := [window.msaa_3d, window.use_taa]
	window.msaa_3d = Viewport.MSAA_DISABLED
	window.use_taa = false
	var display: Node = preload("res://DisplayManager.gd").new()
	add_child_autofree(display)  # Reads the player's settings, whatever they are.
	assert_eq(window.msaa_3d, display.msaa as Viewport.MSAA)
	assert_eq(window.use_taa, bool(display.taa))


func test_a_menu_change_survives_joining() -> void:
	# Galaxy used to keep its own copy of the settings from startup and put it
	# back on the window when a client joined, undoing changes made in the menu.
	var window := get_viewport()
	var before := [window.msaa_3d, window.use_taa]
	var display: Node = preload("res://DisplayManager.gd").new()
	add_child_autofree(display)
	display._on_main_menu_set_msaa(Viewport.MSAA_4X)
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_eq(window.msaa_3d, Viewport.MSAA_4X)
	assert_eq(display.msaa, Viewport.MSAA_4X, "kept for the next time settings apply")
	for setting in ["msaa", "taa", "render_resolution"]:
		assert_false(setting in galaxy, "Galaxy keeps no copy of %s to put back" % setting)
	window.msaa_3d = before[0]
	window.use_taa = before[1]
	window.msaa_3d = before[0]
	window.use_taa = before[1]


## A SubViewport standing in for the main window, with a world of its own, a
## warm-up already drawing in it, and a ZoneView and a zone to show.
func _viewed_during_the_warmup() -> Dictionary:
	var window := SubViewport.new()
	window.world_3d = World3D.new()  # The game window has one.
	var own := window.world_3d
	add_child_autofree(window)
	var view := ZoneView.new()
	window.add_child(view)
	var zone := SubViewport.new()
	zone.own_world_3d = true
	add_child_autofree(zone)
	zone.add_child(Camera3D.new())
	var warmup := RenderWarmup.new()
	window.add_child(warmup)
	await wait_until(func() -> bool: return warmup._zone != null, 30.0)
	view.view(zone)  # --testserver: the game starts while the warm-up runs.
	return {window = window, own = own, view = view, zone = zone, warmup = warmup}


func test_a_zone_viewed_during_the_warmup_stays_on_screen() -> void:
	# The warm-up put back the world it had found, over the zone's: the window
	# showed only the clear colour under the HUD.
	var s: Dictionary = await _viewed_during_the_warmup()
	await wait_for_signal(s.warmup.finished, 5.0)
	var window: SubViewport = s.window
	assert_eq(window.world_3d, s.zone.find_world_3d(), "still the viewed zone")
	assert_eq(window.get_camera_3d().get_parent(), s.view, "through the view's camera")


func test_leaving_a_zone_viewed_during_the_warmup_gives_back_the_windows_world() -> void:
	# Not the warm-up's, which the window had when the view took it.
	var s: Dictionary = await _viewed_during_the_warmup()
	await wait_for_signal(s.warmup.finished, 5.0)
	s.view.clear()
	assert_eq(s.window.world_3d, s.own)
