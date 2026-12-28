extends GutTest
## Hyperspace's speed limit (owner, 2026-12-14: 1.5 km/s, was 2; until fuel or heat limits
## ships instead). System.speed_limit, kept by Ship.forces.total, which the
## server's flight and the pilot's prediction replays both add: they must agree.

const Ticks := preload("res://tests/unit/ticks.gd")
const LIMIT := 1500.0

var galaxy: Galaxy
var normal: System
var hyperspace: System


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	normal = load("res://systems/system_template.tscn").instantiate()
	normal.name = "Normal"
	galaxy.zones.add_system(normal)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	hyperspace.currents_rms = 0.0  # The limit is relative to them: test_hyperspace_currents.gd.
	galaxy.zones.add_system(hyperspace)


func _ship(zone: System, velocity: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.linear_velocity = velocity
	return ship


func test_only_hyperspace_has_one() -> void:
	assert_eq(hyperspace.speed_limit, LIMIT)
	assert_eq(normal.speed_limit, 0.0, "0: none but the engine's own")


func test_full_thrust_stops_gaining_at_the_limit() -> void:
	var ship := _ship(hyperspace, Vector3(0, 0, -1999.9))
	ship._helms()[0].throttle = Vector3(0, 0, -1)
	for tick in 30:
		ship._helms()[0].throttle = Vector3(0, 0, -1)
		ship._rollback_tick(Ticks.DT, tick, true)
	assert_almost_eq(ship.linear_velocity.length(), LIMIT, 0.001)


func test_thrust_across_it_still_turns_the_way_it_goes() -> void:
	# At the limit a pilot must be able to correct sideways, or there is no
	# following a beam at full speed.
	var ship := _ship(hyperspace, Vector3(0, 0, -LIMIT))
	for tick in 60:
		ship._helms()[0].throttle = Vector3(1, 0, 0)
		ship._rollback_tick(Ticks.DT, tick, true)
	assert_gt(ship.linear_velocity.x, 1.0)
	assert_almost_eq(ship.linear_velocity.length(), LIMIT, 0.001)


func test_normal_space_has_no_such_limit() -> void:
	var ship := _ship(normal, Vector3(0, 0, -5000))
	ship._rollback_tick(Ticks.DT, 0, true)
	assert_almost_eq(ship.linear_velocity.length(), 5000.0, 1.0)


func test_a_replay_keeps_the_same_limit() -> void:
	var ship := _ship(hyperspace, Vector3(0, 0, -1990))
	var start := FlightIntegrator.FlightState.new()
	start.linear_velocity = ship.linear_velocity
	var prediction := ShipPrediction.new()
	for tick in range(1, 41):
		ship._helms()[0].throttle = Vector3(0.5, 0, -1)
		prediction.record(tick, ship._helms().map(func(h: HelmCapability) -> Dictionary: return h.input_record()))
		ship._rollback_tick(Ticks.DT, tick, true)
	var replayed := prediction.reconcile(start, 0, 40, ship.flight, Ticks.DT, ship.replay_thrust,
			ship.forces.total)
	assert_almost_eq(replayed.linear_velocity.length(), LIMIT, 0.001)
	# Jolt keeps velocities as 32-bit floats: 1e-4 m/s at 2 km/s.
	assert_almost_eq(replayed.linear_velocity, ship.linear_velocity, Vector3.ONE * 1e-3)


func test_a_ship_comes_into_hyperspace_at_200_m_s_at_most() -> void:
	var entry: SpaceObject = Content.instantiate(&"b5:jump_point")
	normal.add_object(entry)
	var exit: SpaceObject = Content.instantiate(&"b5:jump_point")
	hyperspace.add_object(exit)
	var entrance := entry.get_component(JumpEntrance) as JumpEntrance
	entrance.pair_with(exit)
	var ship := _ship(normal, Vector3(0, 0, -6000))
	entrance.enter(ship, 1)
	var moved := hyperspace.get_ships()[0]
	assert_almost_eq(moved.rides.exit.exit_velocity().length(), 200.0, 0.001, "owner, 2026-12-28: slower")


func test_arriving_without_a_pair_too() -> void:
	var entry: SpaceObject = Content.instantiate(&"b5:jump_point")
	normal.add_object(entry)
	var ship := _ship(normal, Vector3(0, 0, -6000))
	(entry.get_component(JumpEntrance) as JumpEntrance).enter(ship, 1)
	assert_almost_eq(hyperspace.get_ships()[0].linear_velocity.length(), 200.0, 0.001)


## Sends a ship at [param speed] through an entry in hyperspace to its pair in
## normal space, and returns how fast it rides out there.
func _speed_out_of_hyperspace(speed: float) -> float:
	var entry: SpaceObject = Content.instantiate(&"b5:jump_point")
	hyperspace.add_object(entry)
	var exit: SpaceObject = Content.instantiate(&"b5:jump_point")
	normal.add_object(exit)
	var entrance := entry.get_component(JumpEntrance) as JumpEntrance
	entrance.pair_with(exit)
	entrance.enter(_ship(hyperspace, Vector3(0, 0, -speed)), 1)
	return normal.get_ships()[0].rides.exit.exit_velocity().length()


func test_a_ship_leaving_hyperspace_comes_out_at_1_km_s_at_most() -> void:
	# Owner, 2026-12-13: Ran's gate points ships at Babylon 5, 50 km away.
	assert_almost_eq(_speed_out_of_hyperspace(1900.0), 1000.0, 0.001)


func test_a_slower_ship_keeps_its_speed_out_of_hyperspace() -> void:
	assert_almost_eq(_speed_out_of_hyperspace(400.0), 400.0, 0.001)
