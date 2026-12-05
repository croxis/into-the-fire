extends GutTest
## How a ship looks going into a yellow entry vortex (owner, 2026-12-04): it
## shrinks with depth, as if the tunnel were longer than it is (the show scaled
## the model down), and a flash hides it as it leaves for hyperspace. Only the
## look: the ship's body, thrusters and collision shapes keep their size, so its
## flight and prediction are untouched.

var galaxy: Galaxy
var system: System
var point: SpaceObject
var vortex: JumpVortex
var look: VortexLook
var hazard: VortexHazard
var open_at: int


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	point = Content.instantiate(&"b5:jump_point")
	system.add_object(point)
	vortex = point.get_component(JumpVortex)
	look = point.get_component(VortexLook)
	hazard = point.get_component(VortexHazard)
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	timeline.open(0)
	open_at = timeline.ticks_for(&"open")


func _ship(depth: float) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	_move(ship, depth)
	return ship


func _move(ship: Ship, depth: float) -> void:
	ship.place(Transform3D(Basis(), point.global_transform * Vector3(0, 0, -depth)))


func _body_mesh(ship: Ship) -> MeshInstance3D:
	return ship.get_node("Starfury_Main_Body") as MeshInstance3D


func _size(node: Node3D) -> float:
	return node.global_basis.get_scale().x


func test_it_shrinks_with_depth() -> void:
	assert_almost_eq(look.scale_at(0.0), 1.0, 0.0001, "full size at the mouth")
	var half := look.scale_at(hazard.transition_depth * 0.5)
	assert_lt(half, 0.5, "smaller than distance alone would make it")
	assert_lt(look.scale_at(hazard.transition_depth * 0.95), 0.05, "almost gone near the transition")
	assert_almost_eq(look.scale_at(-100.0), 1.0, 0.0001, "in front of the mouth")


func test_a_ship_deep_in_an_entry_looks_smaller() -> void:
	var ship := _ship(hazard.transition_depth * 0.5)
	var full := _size(_body_mesh(ship))
	look.update_looks(open_at, null)
	assert_almost_eq(_size(_body_mesh(ship)), full * look.scale_at(hazard.transition_depth * 0.5), 0.0001)


func test_only_its_look_changes() -> void:
	var ship := _ship(hazard.transition_depth * 0.5)
	var thruster := (ship.get_node("Engines") as Node3D).get_child(0) as Node3D
	var thruster_at := thruster.transform
	var shape_at := (ship.get_node("CollisionShape3D") as Node3D).transform
	var body_basis := ship.global_basis
	look.update_looks(open_at, null)
	assert_eq(thruster.transform, thruster_at, "thrust works from thruster positions")
	assert_eq((ship.get_node("CollisionShape3D") as Node3D).transform, shape_at)
	assert_eq(ship.global_basis, body_basis, "the body keeps its size")


func test_back_out_it_is_full_size_again() -> void:
	var ship := _ship(hazard.transition_depth * 0.5)
	var mesh_at := _body_mesh(ship).transform
	look.update_looks(open_at, null)
	_move(ship, -3000.0)
	look.update_looks(open_at + 1, null)
	assert_eq(_body_mesh(ship).transform, mesh_at)


func test_ships_riding_out_of_an_exit_are_small_deep_in() -> void:
	# They grow back as they ride out of it (owner, 2026-12-05: ships animate
	# out of the blue vortex), the same way they shrank going in.
	vortex.direction = JumpVortex.Direction.EXIT
	var ship := _ship(hazard.transition_depth * 0.5)
	var mesh_at := _body_mesh(ship).transform
	look.update_looks(open_at, null)
	assert_almost_eq(_body_mesh(ship).transform.basis.get_scale().x,
			mesh_at.basis.get_scale().x * look.scale_at(hazard.transition_depth * 0.5), 1e-6)


func test_the_ship_you_are_aboard_shrinks_with_the_cone() -> void:
	# Seen from inside, the vortex is a tunnel (owner, 2026-12-05): your ship
	# and your view (ZoneView, from Ship.view_scale) shrink just as the cone
	# narrows, so its walls stay as far away.
	var depth := hazard.transition_depth * 0.5
	var ship := _ship(depth)
	var full := _size(_body_mesh(ship))
	look.update_looks(open_at, ship)
	var tunnel := 1.0 - depth / hazard.length
	assert_almost_eq(look.tunnel_scale_at(depth), tunnel, 1e-6)
	assert_almost_eq(_size(_body_mesh(ship)), full * tunnel, 1e-4)
	assert_almost_eq(ship.view_scale, tunnel, 1e-6)


func test_out_of_the_vortex_your_view_is_full_size_again() -> void:
	var ship := _ship(hazard.transition_depth * 0.5)
	look.update_looks(open_at, ship)
	_move(ship, -3000.0)
	look.update_looks(open_at + 1, ship)
	assert_eq(ship.view_scale, 1.0)


func test_closing_gives_ships_their_size_back() -> void:
	var ship := _ship(hazard.transition_depth * 0.5)
	var mesh_at := _body_mesh(ship).transform
	look.update_looks(open_at, null)
	(point.get_component(VortexTimeline) as VortexTimeline).close(open_at + 5)
	look.update_looks(open_at + 6, null)
	assert_eq(_body_mesh(ship).transform, mesh_at)


func test_a_flash_hides_a_ship_leaving() -> void:
	var entrance: JumpEntrance = point.get_component(JumpEntrance)
	var at := point.global_transform * Vector3(0, 0, -hazard.transition_depth)
	var flash := entrance.show_flash(at)
	assert_not_null(flash)
	assert_almost_eq(flash.global_position, at, Vector3.ONE * 0.01)
