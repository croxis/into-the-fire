extends GutTest
## Autobreak on ships that brake with their main engines (HelmCapability.
## flip_and_burn), flown from full speed to a stop: one turn, no swinging past,
## whatever the ship weighs. Heavy ships used to hold full turn throttle until
## far too late to stop the spin, and swung back and forth for minutes.

const DT := 1.0 / 60.0
## The way to push moves some 12 degrees as the last of its sideways speed goes,
## and the nose follows it. The swings this is about were 70 degrees and more.
const SWING := 20.0
const HYPERION := "res://ships/earth alliance/hyperion/hyperion.tscn"
const CARRIER := "res://ships/raiders/carrier/carrier.tscn"

var galaxy: Galaxy
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(path: String) -> Ship:
	var ship: Ship = (load(path) as PackedScene).instantiate()
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	return ship


## Autobreak from [param velocity] (the ship's frame at the start, nose -Z):
## {"seconds" to under 0.5 m/s (INF: never), "overshoot": the most degrees the
## main axis moved away from the way to push after first lining up with it,
## "turned": seconds until it was within 5 degrees of it (INF: never)}.
func _brake(ship: Ship, velocity: Vector3) -> Dictionary:
	var helm := (ship.get_node("Consoles/Helm") as Console).get_capability(HelmCapability) as HelmCapability
	var engines: Node = ship.get_node("Engines")
	var flight := FlightIntegrator.from_body(PhysicsServer3D.body_get_direct_state(ship.get_rid()))
	var s := FlightIntegrator.FlightState.new()
	s.transform = Transform3D.IDENTITY
	s.linear_velocity = velocity
	s.angular_velocity = Vector3.ZERO
	var lined_up := false
	var overshoot := 0.0
	var turned := INF
	for i in 60 * 300:
		var to_local := s.transform.basis.inverse()
		var out := helm.assist({"throttle": Vector3.ZERO, "rotation": Vector3.ZERO, "autospin": true,
				"autobreak": true}, to_local * s.linear_velocity, to_local * s.angular_velocity, DT)
		engines.request_thrust(out[0], out[1])
		var push := ship.thrust(s.transform.basis * ship.center_of_mass, s.transform.basis)
		var next := flight.step_velocity(s, push[0], push[1], DT)
		s.linear_velocity = next.linear_velocity
		s.angular_velocity = next.angular_velocity
		if s.angular_velocity.length() > 1e-9:
			s.transform.basis = (Basis(s.angular_velocity.normalized(), s.angular_velocity.length() * DT)
					* s.transform.basis).orthonormalized()
		if s.linear_velocity.length() < 0.5:
			return {"seconds": i * DT, "overshoot": overshoot, "turned": turned}
		if s.linear_velocity.length() > 60.0:  # Below, jets may finish it from any heading.
			var off := rad_to_deg((s.transform.basis * (engines.main_axis() as Vector3)).angle_to(-s.linear_velocity))
			if off < 5.0 and not lined_up:
				lined_up = true
				turned = i * DT
			if lined_up:
				overshoot = maxf(overshoot, off)
	return {"seconds": INF, "overshoot": overshoot, "turned": turned}


func test_heavy_ships_turn_once_and_stop() -> void:
	# A half turn at full jets, half speeding up and half slowing, then the burn;
	# a fifth more for the margins.
	for c in [[HYPERION, 200.0], [HYPERION, 1000.0], [CARRIER, 200.0], [CARRIER, 1000.0]]:
		var ship := _ship(c[0])
		await wait_physics_frames(1)
		var engines: Node = ship.get_node("Engines")
		engines.request_thrust(Vector3.ZERO, Vector3.UP)
		var turning: float = engines.torque_force.y / ship.inertia.y
		var ideal: float = 2.0 * sqrt(PI / turning) + c[1] * ship.mass / engines.max_force_along(engines.main_axis())
		var got := _brake(ship, Vector3(0, 0, -c[1]))
		gut.p("%s from %d m/s: %.0f s (ideal %.0f), overshoot %.1f deg" % [ship.name, c[1], got.seconds, ideal, got.overshoot])
		assert_lt(got.seconds, ideal * 1.2 + 10.0, "%s from %d m/s" % [ship.name, c[1]])
		assert_lt(got.turned, got.seconds, "%s from %d m/s: it lined up" % [ship.name, c[1]])
		assert_lt(got.overshoot, SWING, "%s from %d m/s: it doesn't swing past" % [ship.name, c[1]])
		ship.free()


func test_it_stops_from_any_direction() -> void:
	for way in [Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0.6, 0.5, -0.6), Vector3(0, 0, 1)]:
		var ship := _ship(CARRIER)
		await wait_physics_frames(1)
		var got := _brake(ship, way.normalized() * 200.0)
		assert_lt(got.seconds, 110.0, "moving %s" % way)
		assert_lt(got.overshoot, SWING, "moving %s" % way)
		ship.free()


func test_the_turning_force_it_plans_with_is_what_its_jets_give() -> void:
	for path in [HYPERION, CARRIER]:
		var engines: Node = _ship(path).get_node("Engines")
		for i in 3:
			for way: float in [1.0, -1.0]:
				var axis := Vector3.ZERO
				axis[i] = way
				engines.request_thrust(Vector3.ZERO, axis)
				var given: float = engines.torque_force[i] * way
				assert_almost_eq(engines.max_torque_about(i, way), given, maxf(1.0, absf(given) * 1e-6), "%s axis %d %s" % [path.get_file(), i, way])


func test_jets_shot_out_on_one_axis_leave_it_the_other() -> void:
	# No jets left that pitch it one way: it could not stop a pitch, so it turns by
	# yaw alone, though the shortest way round is a pitch. Only the turn: with
	# unpaired jets, pushing up or down afterwards tumbles it, as in any flight.
	for hurt in [0, 1]:  # Pitch out, then yaw out.
		var ship := _ship(CARRIER)
		await wait_physics_frames(1)
		for t in ship.get_node("Engines").thrusters:
			if t.steers and t.max_torque_vector.normalized()[hurt] > 0.4:
				t.health = 0.0
		var got := _brake(ship, Vector3(0, 0, -200) if hurt == 1 else Vector3(0, 10, -200))
		assert_lt(got.turned, 60.0, "axis %d out" % hurt)
		ship.free()
