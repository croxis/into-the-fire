extends GutTest
## Every ship and station points its nose along -Z and its top along +Y, as Godot
## does (Vector3.FORWARD, Camera3D, look_at). Models that come in facing
## another way are turned in their scene, not in code. Babylon 5 was built
## nose along +X and was turned in 2026-12.


func test_babylon_5_points_its_nose_along_minus_z() -> void:
	var station: Node3D = autofree(Content.instantiate(&"b5:babylon_5"))
	var bays := (station.get_node("rotation/Cobra_Bays") as Node3D).position
	var reactor := (station.get_node("Reactor_Section") as Node3D).position
	assert_lt(bays.z, -3000.0, "the cobra bays are at the nose, ahead on -Z")
	assert_gt(reactor.z, 2000.0, "the reactor is at the tail, on +Z")
	assert_almost_eq(bays.x, 0.0, 1.0, "on the long axis")


func test_babylon_5s_command_deck_looks_ahead() -> void:
	var station: Node3D = autofree(Content.instantiate(&"b5:babylon_5"))
	var section := station.get_node("rotation") as Node3D
	var cnc := section.get_node("CnC") as Node3D
	var camera := cnc.get_node("Camera3D") as Camera3D
	var looks := (section.basis * cnc.basis * camera.basis) * Vector3.FORWARD
	assert_almost_eq(looks.normalized().dot(Vector3.FORWARD), 1.0, 1e-4)


func test_babylon_5_spins_about_its_long_axis() -> void:
	var station: Node3D = autofree(Content.instantiate(&"b5:babylon_5"))
	var section := station.get_node("rotation") as Node3D
	var bays := section.get_node("Cobra_Bays") as Node3D
	var before := bays.position
	section.rotation.z = PI / 3.0
	var after := section.transform * bays.position
	assert_almost_eq(after.z, before.z, 0.01, "turning about Z keeps the bays on the axis")
