extends GutTest
## Every jump point opened into hyperspace (by a gate or a capital ship's jump
## drive) makes a pair (owner, 2026-12-05): the yellow entry where it opens and
## one blue exit in hyperspace, where its ships come out. They open and close
## together; ships ride out of the blue one (VortexRide) and can die in its
## collapse until they are out of its mouth.

var galaxy: Galaxy
var system: System
var hyperspace: System
var gate: SpaceObject
var drive: JumpDrive


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	gate = Content.instantiate(&"b5:jump_gate")
	system.add_object(gate)
	drive = gate.get_component(JumpDrive)


func _points_in(zone: System) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for o in zone.get_objects():
		if o.get_component(VortexTimeline) and not o.is_queued_for_deletion():
			out.append(o)
	return out


## Opens the gate at tick 0; returns the tick its vortex is fully open.
func _open(direction := JumpVortex.Direction.ENTRY) -> int:
	drive.open(0, direction)
	var at := drive.vortex_tick()
	drive.server_tick(at)
	var timeline: VortexTimeline = _points_in(system)[0].get_component(VortexTimeline)
	return at + timeline.ticks_for(&"open")


func test_an_entry_opens_a_blue_exit_in_hyperspace() -> void:
	_open()
	var exits := _points_in(hyperspace)
	assert_eq(exits.size(), 1, "one blue vortex per opening")
	if exits.size() != 1:
		return
	var entry := _points_in(system)[0]
	var exit := exits[0]
	assert_true((exit.get_component(JumpVortex) as JumpVortex).is_exit(), "blue")
	# Placeholder until stars have places in hyperspace: where the entry is.
	assert_almost_eq(exit.global_position, entry.global_position, Vector3.ONE * 1e-6)
	var a: VortexTimeline = entry.get_component(VortexTimeline)
	var b: VortexTimeline = exit.get_component(VortexTimeline)
	assert_eq(b.since_tick, a.since_tick, "opening together")
	assert_eq((entry.get_component(JumpEntrance) as JumpEntrance).exit_point(), exit)


func test_an_exit_opening_makes_no_pair() -> void:
	_open(JumpVortex.Direction.EXIT)
	assert_eq(_points_in(hyperspace).size(), 0)


func test_closing_closes_both() -> void:
	var open_at := _open()
	assert_true(drive.close(open_at + 10))
	var b: VortexTimeline = _points_in(hyperspace)[0].get_component(VortexTimeline)
	assert_eq(b.target, TimedEffect.Target.CLOSED)
	assert_eq(b.since_tick, open_at + 10)


func _ship_at_transition() -> Ship:
	var entry := _points_in(system)[0]
	var hazard: VortexHazard = entry.get_component(VortexHazard)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.place(Transform3D(entry.global_basis, entry.global_transform * Vector3(120, -60, -hazard.transition_depth - 10)))
	ship.linear_velocity = -entry.global_basis.z * 800.0
	return ship


func test_a_ship_entering_rides_out_of_the_blue_one() -> void:
	var open_at := _open()
	var ship := _ship_at_transition()
	var id := ship.ship_id
	var hazard: VortexHazard = _points_in(system)[0].get_component(VortexHazard)
	hazard.server_tick(open_at + 1)
	var arrived := hyperspace.get_ships()
	assert_eq(arrived.size(), 1)
	if arrived.size() != 1:
		return
	var moved: Ship = arrived[0]
	assert_eq(moved.ship_id, id)
	var exit := _points_in(hyperspace)[0]
	var local := exit.global_transform.affine_inverse() * moved.global_position
	var exit_hazard: VortexHazard = exit.get_component(VortexHazard)
	assert_almost_eq(local, Vector3(120, -60, -exit_hazard.transition_depth), Vector3.ONE * 1.0,
			"deep in the blue one, as far off its axis as it went in")
	assert_false(moved.ride_data.is_empty(), "riding out")
	var ride := VortexRide.from_data(moved.ride_data)
	assert_eq(ride.start_tick, open_at + 2, "from the next tick")
	assert_almost_eq(ride.exit_velocity().length(), 200.0, 1.0, "it went in at 800; owner, 2026-12-28: slower")


func test_the_gate_stays_open_while_a_ship_rides_out() -> void:
	var open_at := _open()
	_ship_at_transition()
	var hazard: VortexHazard = _points_in(system)[0].get_component(VortexHazard)
	hazard.server_tick(open_at + 1)
	assert_false(drive.close(open_at + 2), "a ship is still in the pair")


func test_a_collapse_kills_a_ship_still_riding_out() -> void:
	var open_at := _open()
	_ship_at_transition()
	var hazard: VortexHazard = _points_in(system)[0].get_component(VortexHazard)
	hazard.server_tick(open_at + 1)
	var moved: Ship = hyperspace.get_ships()[0]
	var exit := _points_in(hyperspace)[0]
	(exit.get_component(VortexTimeline) as VortexTimeline).close(open_at + 2)  # Its maker failed, say.
	(exit.get_component(VortexHazard) as VortexHazard).server_tick(open_at + 3)
	assert_true(not is_instance_valid(moved) or moved.is_queued_for_deletion())
