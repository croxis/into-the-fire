class_name ZoneView
extends Node
## Draws the zone the local player is viewing in this node's window.
##
## Zones are SubViewports with their own World3D (design doc: zones). They are
## never put on screen themselves. Instead the window renders the zone's world
## directly: [method view] points the window's world_3d at it, and a camera rig
## in the window follows whichever camera is current inside the zone. Game code
## keeps choosing cameras in the zone (ship, console, RTS camera) as before.
##
## Why not show the SubViewport: a texture on screen breaks XR (the headset
## needs the main viewport), costs a second render target per zone, and hides
## the window's own HUD layers behind it.
##
## In XR the rig is an XROrigin3D placed at the zone camera, with an XRCamera3D
## that the headset moves relative to it.

## The least far the zone is drawn to, metres, whatever the source camera says
## (ship cameras keep Godot's 4 km default): the jump gate is 50 km from
## Babylon 5 and must be seen from it (owner, 2026-12-04), and planets and
## moons are drawn as impostors up to 200 km out (SystemSky.IMPOSTOR_FAR).
## Godot's reversed depth buffer keeps this precise.
const MIN_FAR := 300000.0

## The zone being viewed, or null.
var zone: SubViewport

var _rig: Node3D  # A Camera3D (flat screen) or an XROrigin3D (XR).
var _rig_is_xr := false
var _window_world: World3D  # The window's own world, restored by clear().
var _saved_world := false


func _init() -> void:
	# Run after the zone's nodes, so the rig uses this frame's camera position.
	process_priority = 1000


## Shows [param new_zone] in this window.
func view(new_zone: SubViewport) -> void:
	var window := get_viewport()
	if not _saved_world:
		_window_world = RenderWarmup.own_world(window)
		_saved_world = true
	_forget_zone()
	zone = new_zone
	# Its world taken down (Galaxy.end_world): stop drawing it while it is still
	# there, so the window gets its own world back.
	zone.tree_exiting.connect(clear)
	# The window draws the zone now; rendering the SubViewport too would be wasted.
	zone.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# The window's camera hears the zone. A second listener would double every 3D sound.
	zone.audio_listener_enable_3d = false
	window.world_3d = zone.find_world_3d()
	follow()


## Stops viewing; the window gets its own world back.
func clear() -> void:
	if _rig:
		_rig.queue_free()
		remove_child(_rig)
		_rig = null
	_forget_zone()
	zone = null
	# Out of the tree (the game quitting frees the window first): no window to give back.
	if _saved_world and is_inside_tree():
		get_viewport().world_3d = _window_world
		_saved_world = false


func _forget_zone() -> void:
	if zone and is_instance_valid(zone) and zone.tree_exiting.is_connected(clear):
		zone.tree_exiting.disconnect(clear)


## Moves the rig to the zone's current camera. Called every frame.
func follow() -> void:
	if zone == null:
		return
	_ensure_rig()
	_match_size()
	var source := zone.get_camera_3d()
	if source == null:
		return
	var scale := view_scale_of(source)
	if _rig_is_xr:
		_rig.global_transform = eye_of(source)
		var xr_camera := _rig.get_child(0) as XRCamera3D
		xr_camera.near = source.near * scale
		xr_camera.far = maxf(source.far, MIN_FAR)
	else:
		_copy_camera(source, _rig as Camera3D)
		_rig.global_transform = eye_of(source)
		(_rig as Camera3D).near = source.near * scale


## Where [param source] (a zone camera) looks from: its own place, or inside a
## vortex, where its ship is drawn smaller (Ship.view_scale, VortexLook), that
## much nearer the ship's origin (tunnel_view).
static func eye_of(source: Camera3D) -> Transform3D:
	var ship := SpaceObject.owning(source) as Ship
	if ship == null or ship.view_scale >= 1.0:
		return source.global_transform
	return tunnel_view(source.global_transform, ship.global_position, ship.view_scale)


## How small the ship [param source] is in is drawn (1: as it is).
static func view_scale_of(source: Camera3D) -> float:
	var ship := SpaceObject.owning(source) as Ship
	return ship.view_scale if ship else 1.0


## The eye [param view] in a ship drawn [param scale] times its size about
## [param pivot] (its origin): moved toward the pivot as much, looking the same
## way. Hyperspace slice 1c (owner, 2026-12-05): from inside, a vortex is a
## tunnel. The ship and the view shrink as its cone narrows, so its walls stay
## as far away; a perspective view of a scene scaled about the eye is the same.
static func tunnel_view(view: Transform3D, pivot: Vector3, scale: float) -> Transform3D:
	if scale >= 1.0:
		return view
	return Transform3D(view.basis, pivot + (view.origin - pivot) * scale)


## Sends [param event] to the viewed zone, for zone nodes that read input
## events (the RTS camera). Ship controls poll Input and don't need this.
func forward(event: InputEvent) -> void:
	if zone:
		zone.push_input(event)


## The window's 3D render scale for a render resolution setting.
## A resolution of 0 means native.
static func render_scale(resolution: Vector2i, window_size: Vector2) -> float:
	if resolution.x <= 0 or window_size.x <= 0:
		return 1.0
	return clampf(resolution.x / window_size.x, 0.25, 2.0)


func _process(_delta: float) -> void:
	follow()


func _unhandled_input(event: InputEvent) -> void:
	# Only what the window's own UI didn't use reaches the zone.
	forward(event)


## Zone cameras project mouse positions with the zone's own size (RTS camera
## picking), so keep it equal to the window.
func _match_size() -> void:
	var size := Vector2i(get_viewport().get_visible_rect().size)
	if size.x > 0 and zone.size != size:
		zone.size = size


## Makes the rig match the window's mode (flat or XR), creating it if needed.
func _ensure_rig() -> void:
	var want_xr := get_viewport().use_xr
	if _rig and _rig_is_xr == want_xr:
		return
	if _rig:
		_rig.queue_free()
		remove_child(_rig)
	_rig_is_xr = want_xr
	if want_xr:
		var origin := XROrigin3D.new()
		origin.name = "XROrigin"
		var xr_camera := XRCamera3D.new()
		xr_camera.name = "XRCamera"
		origin.add_child(xr_camera)
		_rig = origin
		add_child(_rig)
		xr_camera.current = true
	else:
		var camera := Camera3D.new()
		camera.name = "ViewCamera"
		_rig = camera
		add_child(_rig)
		camera.current = true


static func _copy_camera(from: Camera3D, to: Camera3D) -> void:
	to.global_transform = from.global_transform
	to.projection = from.projection
	to.fov = from.fov
	to.size = from.size
	to.near = from.near
	to.far = maxf(from.far, MIN_FAR)
	to.keep_aspect = from.keep_aspect
	to.h_offset = from.h_offset
	to.v_offset = from.v_offset
	to.cull_mask = from.cull_mask
	to.environment = from.environment
	to.attributes = from.attributes
