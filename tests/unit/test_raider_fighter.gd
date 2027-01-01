extends GutTest
## The Raider fighter's balance (owner, 2026-12-08; 2026-12-31 for raids through the gate): flat out
## forwards, its two aft engines and the cold jets give it 2 g; its two forward engines push in proportion to their size (a
## thruster pushes max_force x its scale); its cold jets, a seventh of a main engine
## each, turn it in pairs whose pushes cancel, so a turn never drifts it. Its
## hot engines don't steer (Thruster.steers) and burn red.

const G := 9.80665
const RED := Color(1.0, 0.15, 0.05)

var system: System
var ship: Ship
var engines: Node


func before_each() -> void:
	system = preload("res://systems/system_template.tscn").instantiate()
	add_child_autofree(system)
	ship = Content.instantiate(&"b5:raider_fighter")
	system.add_ship(ship)
	engines = ship.get_node("Engines")


func _hot() -> Array:
	return engines.thrusters.filter(func(t): return t.scene_file_path == "res://sfx/Thruster.tscn")


func _cold() -> Array:
	return engines.thrusters.filter(func(t): return t.scene_file_path == "res://sfx/Thruster_Cold.tscn")


func test_it_is_the_raider_model() -> void:
	assert_not_null(ship.get_node_or_null("ra_fighter2"), "its own hull, not a tinted Starfury")
	assert_false(ship.is_capital)
	assert_eq(_hot().size(), 4)
	assert_eq(_cold().size(), 12)


func test_flat_out_it_accelerates_at_2_g() -> void:
	assert_almost_eq(Steering.accelerations(ship).forward / G, 2.0, 0.005)


func test_its_forward_engines_push_in_proportion_to_their_size() -> void:
	var main: Node3D = ship.get_node("Engines/Thruster")
	for name in ["Thruster3", "Thruster4"]:
		var t: Node3D = ship.get_node("Engines/" + name)
		assert_gt(t.max_force_vector.dot(Vector3.BACK), 0.0, "%s pushes it backwards" % name)
		assert_almost_eq(t.max_force_vector.length() / main.max_force_vector.length(),
				t.scale.x / main.scale.x, 1e-6, name)


func test_its_hot_engines_do_not_steer_and_burn_red() -> void:
	for t in _hot():
		assert_false(t.steers, "%s would drift it in a turn" % t.name)
		assert_eq(t.color, RED, t.name)
		var plume := t.get_node("engine_plume/Armature/Skeleton3D/Circle") as GeometryInstance3D
		assert_eq(plume.get_instance_shader_parameter(&"plume_color"), Vector3(RED.r, RED.g, RED.b),
				"%s plume" % t.name)


## Every turn, both ways on each axis: torque that way only, and no push.
func test_its_cold_jets_turn_it_without_drift() -> void:
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		for dir in [1.0, -1.0]:
			var turn: Vector3 = axis * dir
			engines.request_thrust(Vector3.ZERO, turn)
			var torque: Vector3 = engines.torque_force
			var fired: Array = engines.thrusters.filter(func(t): return t.power > 0.0)
			assert_eq(fired.size(), 2, "%s: one pair of jets" % turn)
			for t in fired:
				assert_true(t in _cold(), "%s: %s is a cold jet" % [turn, t.name])
			assert_gt(torque.dot(turn), 0.0, "%s turns it that way" % turn)
			assert_lt((torque - turn * torque.dot(turn)).length(), torque.length() * 1e-6,
					"%s: about that axis only" % turn)
			assert_lt(engines.linear_force.length(), 0.01, "%s: no drift (N)" % turn)


## Straight burns along each axis it can burn don't turn it.
func test_straight_burns_do_not_turn_it() -> void:
	for burn in [Vector3.FORWARD, Vector3.BACK, Vector3.UP, Vector3.DOWN]:
		engines.request_thrust(burn, Vector3.ZERO)
		assert_gt(engines.linear_force.dot(burn), 0.0, "%s pushes it that way" % burn)
		assert_lt(engines.torque_force.length(), 1.0, "%s: no turn (N m)" % burn)


## The turn rates the jets give, with Jolt's inertia for its hull: a 180 degree
## yaw from rest in about 7 s (owner's choice, 2026-12-08).
func test_its_turn_rates() -> void:
	var inv := PhysicsServer3D.body_get_direct_state(ship.get_rid()).inverse_inertia
	var rates := {}
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		engines.request_thrust(Vector3.ZERO, axis)
		rates[axis] = rad_to_deg(engines.torque_force.dot(axis) * inv.dot(axis))
	gut.p("Raider fighter, deg/s^2: pitch %.1f, yaw %.1f, roll %.1f" % [rates[Vector3.RIGHT], rates[Vector3.UP], rates[Vector3.BACK]])
	assert_between(rates[Vector3.UP], 10.0, 30.0, "yaw")
	assert_between(rates[Vector3.RIGHT], 20.0, 80.0, "pitch")
	assert_between(rates[Vector3.BACK], 10.0, 40.0, "roll")


## The pilot looks out from the nose (owner, 2026-12-23), and may switch to the
## chase camera and back.
func test_its_pilot_has_a_nose_and_a_chase_camera() -> void:
	var cockpit := ship.get_node("Consoles/Cockpit") as Console
	var nose := ship.get_node("Camera3D") as Camera3D
	var chase := cockpit.get_node("Camera3DChase") as Camera3D
	assert_eq(cockpit.camera, nose, "sits down to the nose view")
	assert_gt((-nose.basis.z).dot(Vector3.FORWARD), 0.99, "looks ahead")
	assert_gt(chase.position.z, 10.0, "behind it")
	assert_gt(chase.position.y, 0.0, "above it")
	assert_eq(cockpit.views_in_turn(), [nose, chase] as Array[Camera3D])


## Small ships that are not fighters: unarmed, and bound to their ship when they
## enter the tree (console_virtual_helm.tscn), not in the scene.
const CIVILIAN := [&"b5:ea_shuttle_cargo"]


func test_every_fighter_has_sensors_and_a_bound_helm() -> void:
	# Without a sensor an NPC never sees an enemy, so it never fights (Raiders
	# sat beside Babylon 5 without firing); without its ship the helm has no
	# flight assist and a launch from a carrier failed.
	for id: StringName in Content.registry.ids(&"ship"):
		if id in CIVILIAN:
			continue
		var craft := Content.instantiate(id) as Ship
		if craft and not craft.is_station and not craft.is_capital:
			assert_not_null(craft.sensor, "%s sees" % id)
			for console in craft.get_node("Consoles").get_children():
				for part in console.get_children():
					if part is HelmCapability:
						assert_eq(part.ship, craft, "%s: its helm's ship" % id)
		if craft:
			craft.free()


func test_every_fighters_guns_fire_forwards() -> void:
	# The guns of a new hull start with no values and their +z (the way they
	# fire) aft: such a fighter never shoots.
	for id: StringName in Content.registry.ids(&"ship"):
		if id in CIVILIAN:
			continue
		var craft := Content.instantiate(id) as Ship
		if craft == null:
			continue
		if craft.is_station or craft.is_capital:
			craft.free()
			continue
		add_child_autofree(craft)
		var guns := craft.get_node("Guns").find_children("*", "Node3D", false).filter(
				func(n: Node) -> bool: return n is Gun)
		assert_gt(guns.size(), 0, "%s is armed" % id)
		for gun: Gun in guns:
			var what := "%s %s" % [id, gun.name]
			assert_gt(gun.speed, 0.0, what + ": bolt speed")
			assert_gt(gun.damage, 0.0, what + ": damage")
			assert_gt(gun.cooldown, 0.0, what + ": cooldown")
			assert_gt(gun.bolt_radius, 0.0, what + ": bolt radius")
			assert_gt(gun.global_basis.z.normalized().dot(-craft.global_basis.z), 0.99, what + " fires forwards")
