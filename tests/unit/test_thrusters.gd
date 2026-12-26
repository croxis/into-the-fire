extends GutTest
## Thrusters work out their push in the ship's own frame, however the ship was
## turned when it entered the tree. The server places a launching ship in its
## bay before adding it; a client's spawner adds it first and moves it after:
## the same ship must push and turn the same on both, or the pilot's own
## prediction disagrees with the server on every tick of a turn.

const SystemScene := preload("res://systems/system_template.tscn")

const Ticks := preload("res://tests/unit/ticks.gd")

var system: System


func before_each() -> void:
	system = SystemScene.instantiate()
	add_child_autofree(system)


func _starfury(turned: Basis) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.transform = Transform3D(turned, Vector3(0, 0, randf() * 1000.0))
	system.add_ship(ship)
	return ship


## [force, torque] in the ship's own frame for these throttles.
func _push(ship: Ship, linear: Vector3, rotation: Vector3) -> Array[Vector3]:
	ship.get_node("Engines").request_thrust(linear, rotation)
	var basis := ship.global_basis
	var push := ship.thrust(basis * ship.center_of_mass, basis)
	return [basis.inverse() * push[0], basis.inverse() * push[1]]


func test_a_ship_turned_as_it_enters_pushes_the_same_way() -> void:
	var straight := _starfury(Basis())
	var turned := _starfury(Basis.from_euler(Vector3(0.7, -2.1, 0.4)))
	for throttles in [[Vector3(0, 0, -1), Vector3.ZERO], [Vector3.ZERO, Vector3(-1, 1, 0)],
			[Vector3(0, 0, -1), Vector3(0, 0, 1)], [Vector3(1, 0, 0), Vector3(1, 0, -1)]]:
		var a := _push(straight, throttles[0], throttles[1])
		var b := _push(turned, throttles[0], throttles[1])
		assert_almost_eq(b[0], a[0], Vector3.ONE * 1e-3, "force for %s" % [throttles])
		assert_almost_eq(b[1], a[1], Vector3.ONE * 1e-2, "torque for %s" % [throttles])


## Forward thrust alone must not turn a ship: the drives are balanced about its
## centre of mass (Starfury thruster positions, 2026-11-30; Hyperion drive
## outputs, 2026-11-30; Raider fighter, 2026-12-08). Each burns through the real ticks, no turn input.
func test_forward_thrust_leaves_a_ship_straight() -> void:
	var stepper := ZoneStepper.new()
	add_child_autofree(stepper)
	for id in [&"b5:aurora_starfury", &"b5:hyperion", &"b5:raider_fighter"]:
		var zone: System = preload("res://systems/system_template.tscn").instantiate()
		add_child_autofree(zone)
		stepper.add_zone(zone)
		var ship: Ship = Content.instantiate(id)
		zone.add_ship(ship)
		var console := ship.get_node_or_null("Consoles/Helm") as Console
		if console == null:
			console = ship.get_node("Consoles/Cockpit") as Console
		var helm := console.get_capability(HelmCapability)
		helm.throttle = Vector3(0, 0, -1)
		await Ticks.run(120)
		assert_gt(ship.linear_velocity.length(), 10.0, "%s really burned" % id)
		assert_lt(ship.angular_velocity.length(), 1e-5, "%s turned on forward thrust alone" % id)


## The Starfury brakes with its four reverse thrusters on all axes, so their
## pushes together must not turn it: each pair of partners sits mirror-image
## about the centre of mass (2026-12-01; the first one was 0.45 mm off).
func test_full_reverse_thrust_does_not_turn_the_starfury() -> void:
	var ship := _starfury(Basis())
	var engines: Node = ship.get_node("Engines")
	var torque := Vector3.ZERO
	for thruster in engines.reverse_thrusters:
		torque += thruster.max_torque_vector
	assert_lt(torque.length(), 1.0, "net torque of all reverse thrusters at full power (N m)")


## Autobreak stops the Starfury without turning it, with autospin off to hide
## nothing (owner's playtest, 2026-12-02). The side thrusters are placed about
## the ship's origin, but Jolt took the centre of mass from the collision box,
## 1.3 m behind it, so every sideways or vertical push also turned the ship.
func test_autobreak_stops_the_starfury_without_turning_it() -> void:
	var stepper := ZoneStepper.new()
	add_child_autofree(stepper)
	stepper.add_zone(system)
	for velocity in [Vector3(0, 0, -30), Vector3(10, 0, 0), Vector3(0, 10, 0), Vector3(-8, 6, -30)]:
		var ship := _starfury(Basis())
		var helm := (ship.get_node("Consoles/Cockpit") as Console).get_capability(HelmCapability) as HelmCapability
		helm.autobreak = true
		helm.autospin = false
		ship.linear_velocity = velocity
		var most_spin := 0.0
		for i in 240:
			helm.throttle = Vector3.ZERO  # The pilot's hands are off, as Character sets each tick.
			await Ticks.run(1, i)
			most_spin = maxf(most_spin, ship.angular_velocity.length())
		assert_lt(ship.linear_velocity.length(), velocity.length() * 0.5, "really braked from %s" % velocity)
		assert_lt(most_spin, 1e-4, "spin (rad/s) while braking from %s" % velocity)
		ship.free()


## Counts how often any of [param ship]'s plumes is shown or hidden from now on.
func _watch_plumes(ship: Ship) -> Array:
	var changes := []
	for thruster in ship.get_node("Engines").thrusters:
		var plume: Node3D = thruster.get_node("engine_plume")
		plume.visibility_changed.connect(func() -> void: changes.append(thruster.name))
	return changes


## Helms ask for thrust every tick. Each request once switched every thruster
## off and on again, light and plume too, for every ship in the world: a tenth
## of a tick on a Steam Deck (2026-12-25).
func test_holding_a_throttle_leaves_the_plumes_alone() -> void:
	var ship := _starfury(Basis())
	var engines: Node = ship.get_node("Engines")
	engines.request_thrust(Vector3(0, 0, -1), Vector3.ZERO)
	var changes := _watch_plumes(ship)
	for i in 3:
		engines.request_thrust(Vector3(0, 0, -1), Vector3.ZERO)
	assert_eq(changes, [])
	assert_true(engines.main_thrusters.all(func(t: Node) -> bool: return t.power == 1.0 and t.get_node("engine_plume").visible))


func test_plumes_and_lights_follow_the_throttle() -> void:
	var ship := _starfury(Basis())
	var engines: Node = ship.get_node("Engines")
	for throttle in [0.0, 1.0, 0.5, 0.0]:  # The first request hides plumes that start shown.
		engines.request_thrust(Vector3(0, 0, -throttle), Vector3.ZERO)
		for t in engines.main_thrusters:
			assert_eq(t.get_node("engine_plume").visible, throttle > 0.0, "%s at %s" % [t.name, throttle])
			var light := t.get_node_or_null("OmniLight3D") as OmniLight3D
			if light:
				assert_almost_eq(light.light_energy, throttle * 4.0, 1e-4, "%s at %s" % [t.name, throttle])


## Damage changes the plume while the throttle is held.
func test_a_destroyed_thruster_stops_burning_at_a_held_throttle() -> void:
	var ship := _starfury(Basis())
	var engines: Node = ship.get_node("Engines")
	var thruster: Node = engines.main_thrusters[0]
	var plume: Node3D = thruster.get_node("engine_plume")
	for step in [[1.0, true], [0.0, false], [1.0, true]]:
		thruster.health = step[0]
		engines.request_thrust(Vector3(0, 0, -1), Vector3.ZERO)
		assert_eq(plume.visible, step[1], "health %s" % step[0])
