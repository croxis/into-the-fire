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
				# Not only at no energy: its shadows are drawn as long as it is visible.
				assert_eq(light.visible, throttle > 0.0, "%s's light at %s" % [t.name, throttle])


## RenderWarmup draws ships nobody flies, to build what their lights' shadows need
## before a game: those lights must be on, or the first burn in a game stutters.
func test_an_engine_never_asked_for_thrust_has_its_light_on() -> void:
	var lights := 0
	for t in _starfury(Basis()).get_node("Engines").thrusters:
		var light := t.get_node_or_null("OmniLight3D") as OmniLight3D
		if light:
			lights += 1
			assert_true(light.visible, t.name)
	assert_gt(lights, 0)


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


# Cheaper ticks, same flight (2026-12-26). Engines remembers which thrusters turn
# the ship each way, and sums skip thrusters that are off. These work every answer
# out the long way, as it was before, and ask for the same to the last bit: the
# server and the pilot's prediction must agree.

## The power each thruster must end up with, asking each one in turn.
func _powers_the_long_way(engines: Node, linear: Vector3, rotation: Vector3) -> Array[float]:
	var out: Array[float] = []
	for t in engines.thrusters:
		var asked := 0.0
		for group: Array in [
				[engines.reverse_thrusters, linear.z],
				[engines.ventral_thrusters, linear.y], [engines.dorsal_thrusters, -linear.y],
				[engines.left_lateral_thrusters, linear.x], [engines.right_lateral_thrusters, -linear.x]]:
			if t in group[0]:
				asked = maxf(asked, group[1])
		if t in engines.main_thrusters and linear.z < 0.0:
			asked = maxf(asked, _burn_the_long_way(engines, t, -linear.z))
		var turns: Vector3 = t.max_torque_vector.normalized()
		for axis in 3:
			if t.steers and ((rotation[axis] > 0 and turns[axis] > 0.4) or (rotation[axis] < 0 and turns[axis] < -0.4)):
				asked = maxf(asked, absf(rotation[axis]))
		out.append(asked if asked >= 0.009 else 0.0)  # Thruster.power's own floor.
	return out


## What main engine [param t] is set to on a forward burn at [param p], worked out
## from its pair's healths: the weaker of the two sets what both push.
func _burn_the_long_way(engines: Node, t: Node, p: float) -> float:
	var partner: Node = engines.main_partner(t)
	if partner == null:
		return p
	if t.health <= 0.0:
		return 0.0
	return p * minf(t.health, partner.health) / t.health


## [force, torque, newtons burnt], every thruster counted, firing or not.
func _push_the_long_way(ship: Ship, centre: Vector3, basis: Basis) -> Array:
	var engines: Node3D = ship.get_node("Engines")
	var force := Vector3.ZERO
	var torque := Vector3.ZERO
	var burnt := 0.0
	for t in engines.thrusters:
		var f: Vector3 = basis * t.force_vector
		force += f
		burnt += (t.force_vector as Vector3).length()
		if not t.trimmed:
			torque += (basis * (engines.transform * t.position) - centre).cross(f)
	return [force, torque, burnt]


## Every throttle on or off each way, alone and together, then some in between.
func _throttles() -> Array:
	var out := []
	var each := []
	for x in [-1.0, 0.0, 1.0]:
		for y in [-1.0, 0.0, 1.0]:
			for z in [-1.0, 0.0, 1.0]:
				each.append(Vector3(x, y, z))
	for linear: Vector3 in each:
		for rotation: Vector3 in each:
			out.append([linear, rotation * 0.6])
	var rng := RandomNumberGenerator.new()
	rng.seed = 26
	for i in 200:
		var v: Array[float] = []
		for n in 6:
			v.append(rng.randf_range(-1.0, 1.0) * [1.0, 0.02, 0.0][rng.randi_range(0, 2)])  # 0.02: about the floor.
		out.append([Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5])])
	return out


## How many of [param throttles] give [param ship] anything but the long way's answer.
func _differences(ship: Ship, throttles: Array) -> int:
	var engines: Node = ship.get_node("Engines")
	var basis := ship.global_basis
	var centre := basis * ship.center_of_mass
	var wrong := 0
	for t: Array in throttles:
		var wanted := _powers_the_long_way(engines, t[0], t[1])
		engines.request_thrust(t[0], t[1])
		var got: Array[float] = []
		got.assign(engines.thrusters.map(func(n: Node) -> float: return n.power))
		var push := _push_the_long_way(ship, centre, basis)
		var flown := ship.thrust(centre, basis)
		if got != wanted or flown[0] != push[0] or flown[1] != push[1] or ShipSensors.thrust_now(ship) != push[2]:
			wrong += 1
	return wrong


func test_every_ship_gets_the_same_thrust_to_the_last_bit() -> void:
	var throttles := _throttles()
	var flown := 0
	for id in Content.registry.ids(&"ship"):
		var ship: Ship = Content.instantiate(id)
		# A gravimetric drive ship's sums are its own (test_gravimetric_drive.gd, test_sentri.gd).
		if not ship.has_node("Engines") or ship.is_station or ship.get_node("Engines").get_children().any(
				func(n: Node) -> bool: return n is GravimetricDrive):
			ship.free()
			continue
		ship.transform = Transform3D(Basis.from_euler(Vector3(0.7, -2.1, 0.4)), Vector3(0, 0, 5000.0 * flown))
		system.add_ship(ship)
		assert_gt(ship.get_node("Engines").thrusters.size(), 0, id)
		assert_eq(_differences(ship, throttles), 0, "%s: throttles that differ" % id)
		ship.get_node("Engines").thrusters[0].health = 0.37  # Damaged.
		assert_eq(_differences(ship, throttles.slice(0, 100)), 0, "%s damaged" % id)
		flown += 1
	assert_gt(flown, 4, "every flying type was tried")


func test_a_thruster_that_changes_turns_the_ship_its_new_way() -> void:
	var ship := _starfury(Basis())
	var throttles := _throttles()
	assert_eq(_differences(ship, throttles.slice(0, 100)), 0)
	var side: Node = ship.get_node("Engines").thrusters.filter(func(t: Node) -> bool:
			return absf(t.max_torque_vector.normalized().y) > 0.4)[0]
	side.max_torque_vector = -side.max_torque_vector
	assert_eq(_differences(ship, throttles), 0, "turning the other way")
	side.steers = false
	assert_eq(_differences(ship, throttles), 0, "no longer steering")
	side.steers = true
	side.position.x = -side.position.x
	side.calculate_vectors()
	assert_eq(_differences(ship, throttles), 0, "moved")
	side.trimmed = true
	side.calculate_vectors()
	assert_eq(_differences(ship, throttles), 0, "trimmed")


## Asked again for what it already has, Engines leaves its thrusters be, unless which of
## them turn the ship has changed since.
func test_a_held_turn_moves_to_the_thrusters_that_still_make_it() -> void:
	var ship := _starfury(Basis())
	var engines: Node = ship.get_node("Engines")
	engines.request_thrust(Vector3.ZERO, Vector3.UP)
	var fired: Array = engines.thrusters.filter(func(t: Node) -> bool: return t.power > 0.0)
	assert_gt(fired.size(), 1)
	fired[0].steers = false
	engines.request_thrust(Vector3.ZERO, Vector3.UP)
	assert_eq(fired[0].power, 0.0, "no longer fired to turn")
	assert_eq(fired[1].power, 1.0)
