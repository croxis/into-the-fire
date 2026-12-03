extends GutTest
## GlassSurface: HUD marks on the Starfury's cockpit window, where the line from
## the pilot's eye to a point crosses the glass (owner, 2026-12-02).

const CANVAS := Vector2(512, 512)

var ship: Ship
var glass: MeshInstance3D
var eye: Camera3D
var surface: GlassSurface


func before_each() -> void:
	ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(ship)
	# Far out and turned: nothing may depend on where the ship is.
	ship.global_transform = Transform3D(Basis.from_euler(Vector3(0.4, 1.1, -0.3)), Vector3(50000, -2000, 9000))
	glass = ship.get_node("AuoraStarfuryWindow")
	eye = ship.get_node("Consoles/Cockpit/Camera3DPilot")
	surface = GlassSurface.new(glass, CANVAS)
	surface.look_from(eye.global_transform)


## [param offset] as seen by the pilot: x right, y up, -z ahead.
func _seen(offset: Vector3) -> Vector3:
	return eye.global_transform.orthonormalized() * offset


## Where on the glass (world space) the canvas shows [param at], or INF.
func _on_glass(at: Vector2) -> Vector3:
	var arrays := glass.mesh.surface_get_arrays(0)
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for f in range(0, index.size(), 3):
		var a := uv[index[f]]
		var b := uv[index[f + 1]] - a
		var c := uv[index[f + 2]] - a
		var det := b.cross(c)
		if absf(det) < 1e-9:
			continue
		var p := at / CANVAS - a
		var s := p.cross(c) / det
		var t := b.cross(p) / det
		if s >= -0.001 and t >= -0.001 and s + t <= 1.001:
			var o := v[index[f]]
			return glass.global_transform * (o + (v[index[f + 1]] - o) * s + (v[index[f + 2]] - o) * t)
	return Vector3.INF


func test_a_mark_covers_its_point_as_the_pilot_sees_it() -> void:
	for offset: Vector3 in [Vector3(0, 0, -1000), Vector3(100, 60, -1000), Vector3(0, 400, -1000),
			Vector3(700, 0, -1000), Vector3(-700, 0, -1000)]:
		var point := _seen(offset)
		var mark := surface.mark(point)
		assert_true(mark.on_screen, "glass toward %s" % offset)
		var on := _on_glass(mark.frame.origin)
		assert_true(on.is_finite(), str(offset))
		if on.is_finite():
			assert_lt((on - eye.global_position).angle_to(point - eye.global_position), 0.005, str(offset))


func test_a_point_behind_gets_an_arrow_on_the_glass() -> void:
	var right := surface.mark(_seen(Vector3(900, 0, 800)))
	assert_false(right.on_screen)
	assert_gt(cos(right.angle), 0.9, "pointing right")
	var on := _on_glass(right.frame.origin)
	assert_true(on.is_finite(), "on the glass, not off it")
	if on.is_finite():
		assert_gt((eye.global_transform.affine_inverse() * on).x, 0.3, "the right-hand pane")
	assert_lt(cos(surface.mark(_seen(Vector3(-900, 0, 800))).angle), -0.9, "pointing left")


func test_a_point_dead_astern_is_still_marked() -> void:
	var mark := surface.mark(_seen(Vector3(0, 0, 1000)))
	assert_false(mark.on_screen)
	assert_true(mark.frame.is_finite())


func test_an_up_tick_looks_upright_from_the_seat() -> void:
	# On a leaning side pane too: a step up the mark is a step up the view.
	var mark := surface.mark(_seen(Vector3(700, 0, -1000)))
	var here := eye.global_transform.affine_inverse() * _on_glass(mark.frame.origin)
	var above := eye.global_transform.affine_inverse() * _on_glass(mark.frame * Vector2(0, -20))
	var step := Vector2(above.x / -above.z - here.x / -here.z, above.y / -above.z - here.y / -here.z)
	assert_gt(step.y, 0.0)
	assert_lt(absf(step.x), step.y * 0.1)
