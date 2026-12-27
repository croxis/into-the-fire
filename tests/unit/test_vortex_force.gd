extends GutTest
## What an open jump vortex does to a ship's flight (owner, 2026-12-04): a
## yellow entry pulls ships in toward its core; a blue exit pushes back 1.5x
## whatever a ship goes in with, thrust and speed alike, so ships can't enter
## it or brake inside it. Worked out the same on the server and in the pilot's
## prediction (Ship._fly, Ship.replay_thrust).
##
## The jump point's origin is the centre of its mouth; the cone runs along -Z.

const DT := 1.0 / 60.0
const MASS := 1000.0

var galaxy: Galaxy
var system: System
var point: SpaceObject
var vortex: JumpVortex
var force: VortexForce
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
	force = point.get_component(VortexForce)
	hazard = point.get_component(VortexHazard)
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	timeline.open(0)
	open_at = timeline.ticks_for(&"open")


func _on(at: Vector3, velocity := Vector3.ZERO, thrust := Vector3.ZERO, tick := -1) -> Vector3:
	return force.force_on(at, velocity, thrust, MASS, 10.0, DT, open_at if tick < 0 else tick)


# --- Entry (yellow): pulled in toward the core.

func test_an_entry_pulls_a_ship_in_toward_its_core() -> void:
	var f := _on(Vector3(0, 0, -100))
	assert_almost_eq(f.normalized(), Vector3.FORWARD, Vector3.ONE * 0.001, "along -Z, into the cone")
	assert_almost_eq(f.length(), MASS * force.pull_acceleration, 0.01)


func test_off_the_axis_it_pulls_toward_the_point_of_the_cone() -> void:
	# Toward the point, so the pull alone never takes a ship into the wall.
	var at := Vector3(500, 300, -2000)
	var apex := Vector3(0, 0, -hazard.length)
	assert_almost_eq(_on(at).normalized(), (apex - at).normalized(), Vector3.ONE * 0.001)


func test_outside_the_cone_nothing_pulls() -> void:
	assert_eq(_on(Vector3(0, 0, 3000)), Vector3.ZERO, "in front of the mouth")
	assert_eq(_on(Vector3(5000, 0, -2000)), Vector3.ZERO, "beside the cone")


func test_only_while_fully_open() -> void:
	assert_eq(_on(Vector3(0, 0, -100), Vector3.ZERO, Vector3.ZERO, open_at - 1), Vector3.ZERO)


# --- Exit (blue): pushed back out with 1.5x what it goes in with.

func test_an_exit_turns_a_coasting_ship_back_out() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var v := Vector3(0, 0, -200)  # Going in.
	var after := v + _on(Vector3(0, 0, -100), v) / MASS * DT
	assert_almost_eq(after, Vector3(0, 0, 100), Vector3.ONE * 0.001, "out at half the speed it went in")


func test_an_exit_pushes_back_1_5x_inward_thrust() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var thrust := Vector3(0, 0, -50000)
	assert_almost_eq(_on(Vector3(0, 0, -100), Vector3.ZERO, thrust), -1.5 * thrust, Vector3.ONE * 0.01)


func test_a_ship_braking_on_its_way_out_is_pushed_out() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var v := Vector3(0, 0, 300)  # On its way out...
	var brake := Vector3(0, 0, -80000)  # ...thrusting back in to brake.
	assert_almost_eq(_on(Vector3(0, 0, -4000), v, brake), -1.5 * brake, Vector3.ONE * 0.01)


func test_going_out_or_sideways_an_exit_leaves_it_alone() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	assert_eq(_on(Vector3(0, 0, -100), Vector3(40, 0, 300), Vector3(1000, 0, 0)), Vector3.ZERO)


func test_an_exit_stops_a_ship_at_the_mouth() -> void:
	# Partway in through the mouth counts: it can't get in at all.
	vortex.direction = JumpVortex.Direction.EXIT
	var v := Vector3(0, 0, -200)
	assert_ne(_on(Vector3(0, 0, 5), v), Vector3.ZERO, "its front is past the mouth")
	assert_eq(_on(Vector3(0, 0, 500), v), Vector3.ZERO, "still clear of it")


# --- In flight: the server and the pilot's prediction both feel it.

func _ship(at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), point.global_transform * at))
	return ship


func test_a_flying_ship_feels_it() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	var ship := _ship(Vector3(0, 0, -100))
	ship.linear_velocity = Vector3(0, 0, -200)
	ship._fly(DT, open_at)
	assert_gt(ship.linear_velocity.z, 0.0, "turned back out")


func test_prediction_replays_it() -> void:
	# Every replayed tick, with input recorded or not (a coasting tick feels it too).
	var ship := _ship(Vector3(0, 0, -100))
	ship._fly(DT, open_at)  # Reads its mass from Jolt.
	var start := FlightIntegrator.FlightState.new()
	start.transform = ship.global_transform
	var replayed := ship.reconciler.prediction.reconcile(start, open_at, open_at + 10, ship.flight, DT,
			ship.replay_thrust, ship.forces.vortex)
	assert_lt((point.global_transform.affine_inverse().basis * replayed.linear_velocity).z, -1.0, "pulled in")


func test_the_server_and_the_replay_agree() -> void:
	# The point of putting it in both: one tick of flight and one replayed tick
	# from the same state give the same velocity.
	vortex.direction = JumpVortex.Direction.EXIT
	var ship := _ship(Vector3(0, 0, -100))
	ship._fly(DT, open_at)  # Reads its mass from Jolt.
	var start := FlightIntegrator.FlightState.new()
	start.transform = ship.global_transform
	start.linear_velocity = point.global_transform.basis * Vector3(30, 0, -150)
	ship.linear_velocity = start.linear_velocity
	ship.angular_velocity = Vector3.ZERO
	ship._fly(DT, open_at + 1)
	var replayed := ship.reconciler.prediction.reconcile(start, open_at, open_at + 1, ship.flight, DT,
			ship.replay_thrust, ship.forces.vortex)
	assert_almost_eq(replayed.linear_velocity, ship.linear_velocity, Vector3.ONE * 0.0001)


func test_a_turned_exit_pushes_along_its_own_axis() -> void:
	vortex.direction = JumpVortex.Direction.EXIT
	point.global_transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(1000, 0, 0))
	var inward := -point.global_transform.basis.z
	var at := point.global_transform * Vector3(0, 0, -100)
	var v := inward * 200.0 + Vector3.UP * 40.0
	var f := force.force_on(at, v, Vector3.ZERO, MASS, 10.0, DT, open_at)
	assert_almost_eq(v + f / MASS * DT, -inward * 100.0 + Vector3.UP * 40.0, Vector3.ONE * 0.001,
			"only the inward part turns round")


func test_closing_it_lets_go() -> void:
	(point.get_component(VortexTimeline) as VortexTimeline).close(open_at + 10)
	assert_eq(_on(Vector3(0, 0, -100), Vector3.ZERO, Vector3.ZERO, open_at + 11), Vector3.ZERO)


func test_a_vortex_in_another_system_does_not_reach() -> void:
	var other: System = load("res://systems/system_template.tscn").instantiate()
	other.name = "Elsewhere"
	galaxy.zones.add_system(other)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	other.add_ship(ship)
	ship.place(Transform3D(Basis(), point.global_transform * Vector3(0, 0, -100)))
	assert_eq(VortexForce.total_on(ship, ship.global_position, Vector3.ZERO, Vector3.ZERO, MASS, DT, open_at),
			Vector3.ZERO)
