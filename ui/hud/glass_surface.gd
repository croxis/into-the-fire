class_name GlassSurface
extends HudSurface
## A cockpit window as a HUD: a mesh in the ship whose texture is a SubViewport.
## A mark goes where the line from the pilot's eye to its point crosses the
## glass, found by its UVs, so it covers the ship behind it. It is shaped so
## that it looks upright and undistorted from the eye, whatever way the pane
## leans. What misses the glass (a strut, or out of view) gets an arrow at the
## glass's edge.
##
## The eye is the zone's camera, which moves with the ship, plus the headset's
## offset in XR. Not the window's camera: that one follows a moment later, and at
## 100 m/s a moment is metres, with the glass one metre away.

## A mark's pixel, as an angle: as large as on a 1080-line, 75 degree view.
const PIXEL := 2.0 * 0.7673 / 1080.0
## Looking for the glass's edge: step and farthest, in radians, and how far in
## from the edge an arrow sits.
const STEP := 0.025
const FARTHEST := 2.0
const EDGE_MARGIN := 0.04

var _glass: MeshInstance3D
var _canvas: Vector2
var _triangles: TriangleMesh
var _corners := PackedVector3Array()  # Three a face.
var _uvs := PackedVector2Array()
var _view := Transform3D()  # The eye, in the glass's space.


func _init(glass: MeshInstance3D, canvas: Vector2) -> void:
	_glass = glass
	_canvas = canvas
	_triangles = glass.mesh.generate_triangle_mesh()
	for surface in glass.mesh.get_surface_count():
		var arrays := glass.mesh.surface_get_arrays(surface)
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			_corners.append(arrays[Mesh.ARRAY_VERTEX][i])
			_uvs.append(arrays[Mesh.ARRAY_TEX_UV][i])


func begin(item: CanvasItem, galaxy: Galaxy) -> bool:
	if galaxy == null or galaxy.zone_view.zone == null:
		return false
	var source := galaxy.zone_view.zone.get_camera_3d()
	if source == null:
		return false
	var view := ZoneView.eye_of(source)  # Nearer the ship's origin in a vortex's tunnel.
	var head := galaxy.get_viewport().get_camera_3d() as XRCamera3D
	look_from(view * head.transform if head else view)
	return item.is_inside_tree()


func canvas_size() -> Vector2:
	return _canvas


## Sets the eye (world space).
func look_from(view: Transform3D) -> void:
	_view = _glass.global_transform.affine_inverse() * view.orthonormalized()


func eye() -> Vector3:
	return _glass.global_transform * _view.origin


func across(direction: Vector3) -> Vector2:
	return _across(_glass.global_basis.orthonormalized() * _view.basis, direction)


func mark(point: Vector3) -> Dictionary:
	var to := (_glass.global_transform.affine_inverse() * point - _view.origin).normalized()
	var found := _frame(to)
	if found != Transform2D():
		return {"on_screen": true, "angle": 0.0, "frame": found}
	# Its direction across the view; straight behind: below.
	var local := _view.basis.inverse() * to
	var across := Vector2(local.x, -local.y)
	if across.length() < 0.001:
		across = Vector2.DOWN
	var angle := across.angle()
	var ahead := -_view.basis.z
	var side := (_view.basis * Vector3(across.x, -across.y, 0.0)).normalized()
	# Out from dead ahead toward it: the last place there is glass.
	var last := -1.0
	var turn := 0.0
	var limit := minf(ahead.angle_to(to), FARTHEST)
	while turn < limit:
		if not _hit(ahead * cos(turn) + side * sin(turn)).is_empty():
			last = turn
		turn += STEP
	if last >= 0.0:
		for edge: float in [maxf(last - EDGE_MARGIN, 0.0), last]:
			found = _frame(ahead * cos(edge) + side * sin(edge))
			if found != Transform2D():
				return {"on_screen": false, "angle": angle, "frame": found}
	return {"on_screen": false, "angle": angle, "frame": Transform2D(0.0, -_canvas)}  # No glass that way.


func _hit(direction: Vector3) -> Dictionary:
	return _triangles.intersect_ray(_view.origin, direction)


## The canvas transform of a mark seen along [param direction] (glass space), or
## the identity when there is no glass there.
func _frame(direction: Vector3) -> Transform2D:
	var hit := _hit(direction)
	if hit.is_empty():
		return Transform2D()
	var face: int = hit.face_index * 3
	var right := direction.cross(_view.basis.y).normalized()
	var down := direction.cross(right).normalized()
	var at := _canvas_at(face, direction)
	const SPAN := 10.0  # Pixels: the pane is flat, so it barely matters.
	return Transform2D((_canvas_at(face, direction + right * PIXEL * SPAN) - at) / SPAN,
			(_canvas_at(face, direction + down * PIXEL * SPAN) - at) / SPAN, at)


## Where the line along [param direction] crosses the plane of [param face]
## (its first corner), on the canvas. The face's UVs carry on past its edges.
func _canvas_at(face: int, direction: Vector3) -> Vector2:
	var a := _corners[face]
	var u := _corners[face + 1] - a
	var v := _corners[face + 2] - a
	var n := u.cross(v)
	var p := _view.origin + direction * (n.dot(a - _view.origin) / n.dot(direction)) - a
	var s := p.cross(v).dot(n) / n.length_squared()
	var t := u.cross(p).dot(n) / n.length_squared()
	return (_uvs[face] + (_uvs[face + 1] - _uvs[face]) * s + (_uvs[face + 2] - _uvs[face]) * t) * _canvas
