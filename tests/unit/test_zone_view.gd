extends GutTest
## ZoneView: the main window draws the viewed zone's world through a camera rig
## that follows the zone's active camera.
##
## A SubViewport stands in for the main window, so the test runner's own window
## is left alone.

var window: SubViewport
var zone: SubViewport
var zone_camera: Camera3D
var view: ZoneView


func before_each() -> void:
	window = SubViewport.new()
	window.size = Vector2i(640, 360)
	add_child_autofree(window)

	zone = SubViewport.new()
	zone.own_world_3d = true
	zone.audio_listener_enable_3d = true
	add_child_autofree(zone)
	zone_camera = _camera_in_zone(Vector3(100, 20, -5), 50.0)

	view = ZoneView.new()
	window.add_child(view)


func _camera_in_zone(at: Vector3, fov: float) -> Camera3D:
	var camera := Camera3D.new()
	zone.add_child(camera)
	camera.global_transform = Transform3D(Basis.from_euler(Vector3(0.1, 0.5, 0)), at)
	camera.fov = fov
	camera.near = 0.3
	camera.far = 30000.0
	camera.current = true
	return camera


func test_view_shows_the_zone_world() -> void:
	view.view(zone)
	assert_eq(window.world_3d, zone.find_world_3d())


func test_zone_matches_the_window_size() -> void:
	# Zone cameras project mouse rays (RTS camera) with the zone's size.
	view.view(zone)
	assert_eq(zone.size, window.size)
	window.size = Vector2i(800, 600)
	view.follow()
	assert_eq(zone.size, Vector2i(800, 600))


func test_zone_stops_rendering_and_listening() -> void:
	view.view(zone)
	assert_eq(zone.render_target_update_mode, SubViewport.UPDATE_DISABLED,
			"the main window draws it; rendering it again would be wasted")
	assert_false(zone.audio_listener_enable_3d, "otherwise 3D sounds play twice")


func test_rig_follows_the_zone_camera() -> void:
	view.view(zone)
	view.follow()
	var rig := window.get_camera_3d()
	assert_not_null(rig)
	assert_ne(rig, zone_camera, "the rig is the window's own camera")
	assert_true(rig.global_transform.is_equal_approx(zone_camera.global_transform))
	assert_eq(rig.fov, 50.0)
	assert_eq(rig.near, 0.3)
	assert_eq(rig.far, ZoneView.MIN_FAR, "its 30 km raised to the least")


func test_rig_follows_a_camera_switch() -> void:
	view.view(zone)
	var other := _camera_in_zone(Vector3(-40, 0, 0), 70.0)
	view.follow()
	assert_true(window.get_camera_3d().global_transform.is_equal_approx(other.global_transform))
	assert_eq(window.get_camera_3d().fov, 70.0)


func test_clear_gives_the_window_its_own_world_back() -> void:
	var own := window.find_world_3d()
	view.view(zone)
	view.clear()
	assert_eq(window.find_world_3d(), own)
	assert_null(view.zone)


func test_xr_uses_an_origin_at_the_zone_camera() -> void:
	window.use_xr = true
	view.view(zone)
	view.follow()
	var xr_camera := window.get_camera_3d()
	assert_true(xr_camera is XRCamera3D, "the headset drives the camera in XR")
	var origin := xr_camera.get_parent() as XROrigin3D
	assert_not_null(origin)
	assert_true(origin.global_transform.is_equal_approx(zone_camera.global_transform),
			"the player's head moves relative to the ship's camera position")


func test_input_is_forwarded_to_the_zone() -> void:
	var script := GDScript.new()
	script.source_code = "extends Node\nvar got: Array = []\nfunc _unhandled_input(e): got.append(e)\n"
	script.reload()
	var listener := Node.new()
	listener.set_script(script)
	zone.add_child(listener)
	view.view(zone)

	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	view.forward(key)

	assert_eq(listener.got.size(), 1)


func test_render_scale() -> void:
	assert_eq(ZoneView.render_scale(Vector2i.ZERO, Vector2(1920, 1080)), 1.0, "0 means native")
	assert_eq(ZoneView.render_scale(Vector2i(960, 540), Vector2(1920, 1080)), 0.5)
	assert_eq(ZoneView.render_scale(Vector2i(100, 50), Vector2(1920, 1080)), 0.25, "clamped")


func test_far_enough_to_see_the_jump_gate_from_babylon_5() -> void:
	# Ship cameras keep Godot's 4 km default; the gate is 35 km from B5 (owner).
	var source := Camera3D.new()
	var rig := Camera3D.new()
	add_child_autofree(source)
	add_child_autofree(rig)
	ZoneView._copy_camera(source, rig)
	assert_gte(rig.far, ZoneView.MIN_FAR)
	assert_gte(ZoneView.MIN_FAR, 50000.0)
	source.far = ZoneView.MIN_FAR * 2.0
	ZoneView._copy_camera(source, rig)
	assert_eq(rig.far, ZoneView.MIN_FAR * 2.0, "a camera that sees further keeps its own")


func test_inside_a_vortex_the_view_shrinks_with_the_ship() -> void:
	# Hyperspace slice 1c (owner, 2026-12-05): from inside, the vortex is a
	# tunnel. The ship the camera is in is drawn smaller (VortexLook,
	# Ship.view_scale), and the eye moves toward the ship's origin by as much,
	# so the cockpit looks the same and the narrowing walls stay as far away.
	var eye := Transform3D(Basis.from_euler(Vector3(0.1, 0.5, 0)), Vector3(10, 2, -1))
	var pivot := Vector3(10, 0, 0)
	var seen := ZoneView.tunnel_view(eye, pivot, 0.25)
	assert_eq(seen.basis, eye.basis, "looking the same way")
	assert_almost_eq(seen.origin, Vector3(10, 0.5, -0.25), Vector3.ONE * 1e-9)
	assert_eq(ZoneView.tunnel_view(eye, pivot, 1.0), eye, "outside a vortex, as it is")


func test_a_zone_taken_down_is_no_longer_shown() -> void:
	# A world restart (Galaxy.end_world) frees the viewed zone under the view.
	var own_world := World3D.new()  # The game window has one.
	window.world_3d = own_world
	view.view(zone)
	remove_child(zone)
	zone.free()
	view.follow()
	assert_null(view.zone)
	assert_eq(window.world_3d, own_world, "the window's own world back")


func test_viewing_the_same_zone_again_is_fine() -> void:
	view.view(zone)
	view.view(zone)  # A respawn in the same system: no second connection (an error).
	assert_eq(view.zone, zone)


func test_quitting_frees_the_view_before_its_zone() -> void:
	view.view(zone)
	window.remove_child(view)  # The game quitting: the window goes first.
	remove_child(zone)
	zone.free()  # Its tree_exiting would call clear() on a view with no viewport.
	assert_null(view.zone)
	view.free()
