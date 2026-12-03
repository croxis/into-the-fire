class_name HudSurface
extends RefCounted
## What a targeting HUD's marks are drawn on. This one is the whole game window,
## seen by the window's camera: the default for every ship. GlassSurface is a
## cockpit's window in the world.

var _camera: Camera3D
var _size := Vector2.ZERO


## Before drawing a frame on [param item]. False: nothing to draw on.
func begin(item: CanvasItem, _galaxy: Galaxy) -> bool:
	_camera = item.get_viewport().get_camera_3d()
	_size = item.get_viewport_rect().size
	return _camera != null


## The size of what is drawn on, in canvas pixels (marks must stay on it).
func canvas_size() -> Vector2:
	return _size


## Where the player looks from (world space).
func eye() -> Vector3:
	return _camera.global_position


## Where [param point] (world space) goes: {on_screen, angle, frame}. Draw its
## mark around the origin under [member frame]. Off screen, the frame is at the
## edge and angle points toward the point (ContactBrackets.place).
func mark(point: Vector3) -> Dictionary:
	var at := ContactBrackets.place(_camera, point, _size)
	return {"on_screen": at.on_screen, "angle": at.angle, "frame": Transform2D(0.0, at.position)}
