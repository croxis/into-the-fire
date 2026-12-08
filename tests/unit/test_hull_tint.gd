extends GutTest
## HullTint: a stand-in hull's colour, laid over its meshes' own materials.


func _ship_with_meshes() -> Node3D:
	var ship := Node3D.new()
	var body := MeshInstance3D.new()
	body.name = "Body"
	ship.add_child(body)
	var part := MeshInstance3D.new()
	part.name = "Part"
	body.add_child(part)
	var glass := MeshInstance3D.new()
	glass.name = "Glass"
	ship.add_child(glass)
	return ship


func test_tints_the_meshes_at_and_under_its_targets_only() -> void:
	var ship := _ship_with_meshes()
	var tint := HullTint.new()
	tint.color = Color(0.9, 0.3, 0.2)
	tint.targets = [NodePath("Body")]
	ship.add_child(tint)
	add_child_autofree(ship)
	var body := ship.get_node("Body") as MeshInstance3D
	var part := ship.get_node("Body/Part") as MeshInstance3D
	var glass := ship.get_node("Glass") as MeshInstance3D
	assert_not_null(body.material_overlay)
	assert_not_null(part.material_overlay, "children of a target too")
	assert_null(glass.material_overlay, "not a target")
	var m := body.material_overlay as StandardMaterial3D
	assert_eq(m.albedo_color, tint.color)
	assert_eq(m.blend_mode, BaseMaterial3D.BLEND_MODE_MUL, "multiplies, so the texture's detail shows")


func test_one_material_is_shared() -> void:
	var ship := _ship_with_meshes()
	var tint := HullTint.new()
	tint.targets = [NodePath("Body"), NodePath("Glass")]
	ship.add_child(tint)
	add_child_autofree(ship)
	assert_same((ship.get_node("Body") as MeshInstance3D).material_overlay,
			(ship.get_node("Glass") as MeshInstance3D).material_overlay)
