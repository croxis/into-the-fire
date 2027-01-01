extends GutTest
## Placeholder routes through hyperspace (owner, 2026-12-12; until star anchors and
## beacons, hyperspace slice 2): a scenario gives each system's gate a point in
## hyperspace (Scenario.hyperspace_points, System.hyperspace_point). Ships going in
## through the gate come out at that point. A ship in hyperspace that comes within
## the arrival range of the point's nav beacon (BeaconRoute, owner 2026-12-12),
## having been further out, makes the gate open for it: a blue exit at the gate
## in its own system and a yellow entry at the point in hyperspace, its mouth
## facing the ship. Flying through the
## entry takes it out of the gate's blue exit.

const POINT := Vector3(0, 0, 50000)

var galaxy: Galaxy
var system: System
var hyperspace: System
var gate: SpaceObject
var drive: JumpDrive
var control: JumpGateControl
var beacon: SpaceObject
var route: BeaconRoute


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	system.hyperspace_point = POINT
	galaxy.zones.add_system(system)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	gate = Content.instantiate(&"b5:jump_gate")
	system.add_object(gate)
	gate.place(Transform3D(Basis(), Vector3(1.0e6, 0, 0)))
	drive = gate.get_component(JumpDrive)
	control = gate.get_component(JumpGateControl)
	NavBeacons.place_all(galaxy)
	beacon = hyperspace.get_node("ships/System Beacon")
	route = beacon.get_component(BeaconRoute)


func _points_in(zone: System) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for o in zone.get_objects():
		if o.get_component(VortexTimeline) and not o.is_queued_for_deletion():
			out.append(o)
	return out


func _starfury(zone: System, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	ship.linear_velocity = velocity
	return ship


## One server tick of the beacon's watch and the gate's automation.
func _tick(tick: int) -> void:
	route.server_tick(tick)
	control.server_tick(tick)


## Runs the gate's automation and drive from [param from] to [param to].
func _run(from: int, to: int) -> void:
	for tick in range(from, to + 1):
		_tick(tick)
		drive.server_tick(tick)


# --- Into hyperspace -----------------------------------------------------------

func test_going_in_comes_out_at_the_gates_point() -> void:
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var exits := _points_in(hyperspace)
	assert_eq(exits.size(), 1)
	if exits.size() != 1:
		return
	var entry := _points_in(system)[0]
	# As far from the point as the gate's mouth is from the gate.
	assert_almost_eq(exits[0].global_position, POINT + entry.global_position - gate.global_position,
			Vector3.ONE * 1e-3)


func test_a_system_without_a_point_keeps_its_own_coordinates() -> void:
	system.hyperspace_point = System.NO_HYPERSPACE_POINT
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var entry := _points_in(system)[0]
	assert_almost_eq(_points_in(hyperspace)[0].global_position, entry.global_position, Vector3.ONE * 1e-6)


# --- Out of hyperspace ---------------------------------------------------------

func test_a_ship_flying_up_to_the_point_opens_the_gate_for_it() -> void:
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000), Vector3(0, 0, -300))
	_tick(1)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "20 km out: not yet")
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 11000)))
	_tick(2)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "11 km out: not yet (owner, 2026-12-31; it was 15)")
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(3)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "within 10 km")
	assert_eq(drive.direction(), JumpVortex.Direction.EXIT, "a blue exit at the gate")
	drive.server_tick(drive.vortex_tick())
	var exits := _points_in(system)
	var entries := _points_in(hyperspace)
	assert_eq(exits.size(), 1)
	assert_eq(entries.size(), 1)
	if exits.size() != 1 or entries.size() != 1:
		return
	assert_true((exits[0].get_component(JumpVortex) as JumpVortex).is_exit(), "blue in the system")
	var entry := entries[0]
	assert_true((entry.get_component(JumpVortex) as JumpVortex).is_entry(), "yellow in hyperspace")
	assert_almost_eq(entry.global_position, POINT, Vector3.ONE * 1e-3, "at the gate's point")
	var local := entry.global_transform.affine_inverse() * ship.global_position
	assert_almost_eq(local, Vector3(0, 0, 9000), Vector3.ONE * 1.0, "its mouth faces the ship")
	assert_eq((entry.get_component(JumpEntrance) as JumpEntrance).exit_point(), exits[0], "paired")


func test_the_beacon_watches_for_ships_for_its_gate() -> void:
	assert_not_null(route)
	assert_almost_eq(route.arrival_range, 10000.0, 1e-6, "owner, 2026-12-31: 10 km")
	assert_eq(route.gate(), gate)


func test_the_gate_opens_where_its_beacon_is() -> void:
	beacon.place(Transform3D(Basis(), POINT + Vector3(5000, 0, 0)))
	var ship := _starfury(hyperspace, beacon.global_position + Vector3(0, 0, 20000))
	_tick(1)
	ship.place(Transform3D(Basis(), beacon.global_position + Vector3(0, 0, 9000)))
	_tick(2)
	drive.server_tick(drive.vortex_tick())
	var entries := _points_in(hyperspace)
	assert_eq(entries.size(), 1)
	if entries.size() == 1:
		assert_almost_eq(entries[0].global_position, beacon.global_position, Vector3.ONE * 1e-3)


func test_without_its_beacon_the_gate_does_not_open_from_hyperspace() -> void:
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	_tick(1)
	beacon.leave()
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)  # Its route runs once more as it goes: it must not open the gate.
	assert_eq(drive.target, TimedEffect.Target.CLOSED)


func test_the_entry_in_hyperspace_stands_as_an_upright_gate_does() -> void:
	# Owner 2026-12-12: the oval was 90 degrees off. A gate's mouth has its
	# narrow axis (X) along the gate's up, so an upright gate shows a wide,
	# level oval; the entry in hyperspace does the same.
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)
	drive.server_tick(drive.vortex_tick())
	var entries := _points_in(hyperspace)
	assert_eq(entries.size(), 1)
	if entries.size() != 1:
		return
	var b := entries[0].global_basis
	assert_almost_eq(b.x.dot(Vector3.UP), 1.0, 1e-6, "narrow axis up")
	assert_almost_eq(absf(b.y.dot(Vector3.UP)), 0.0, 1e-6, "wide axis level")
	var local := entries[0].global_transform.affine_inverse() * ship.global_position
	assert_almost_eq(local, Vector3(0, 0, 9000), Vector3.ONE * 1.0, "still facing the ship")


func test_a_ship_that_came_out_at_the_point_does_not_reopen_the_gate() -> void:
	_starfury(hyperspace, POINT + Vector3(0, 0, 2000))
	_run(1, 10)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "it has not been away yet")


func test_a_ship_inside_range_that_asks_gets_the_exit() -> void:
	# NPC travel slice 3 (owner, 2026-12-14): a ship already within range that
	# was never further out (it came out here, then was sent back) asks.
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 2000))
	_run(1, 10)
	assert_eq(drive.target, TimedEffect.Target.CLOSED)
	route.ask_for_exit(ship)
	_run(11, 12)
	assert_eq(drive.target, TimedEffect.Target.OPEN)


func test_a_ship_that_asks_while_the_gate_recharges_gets_it_once_ready() -> void:
	_recharging_from(1)
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 2000))
	route.ask_for_exit(ship)
	_run(2, 10)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "still recharging")
	var ready := 1 + drive.recharge_ticks()
	_run(ready - 2, ready + 1)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "kept asking: open once ready")


func test_coming_back_to_the_point_opens_it() -> void:
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 2000))
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 11000)))
	_tick(2)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(3)
	assert_eq(drive.target, TimedEffect.Target.OPEN)


func test_a_hostile_ship_opens_it_too() -> void:
	# Owner, 2026-12-13: gates serve every ship, whatever its side.
	var ours := galaxy.factions.create("Ours")
	var theirs := galaxy.factions.create("Theirs")
	galaxy.factions.set_score(theirs, ours, -30)
	gate.faction_id = ours.faction_id
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	ship.faction_id = theirs.faction_id
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)
	assert_eq(drive.target, TimedEffect.Target.OPEN)


func test_it_waits_open_for_a_ship_still_flying_up() -> void:
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)
	var idle := roundi(control.idle_close_seconds / NetworkTime.ticktime)
	_run(3, drive.vortex_tick() + 600 + idle)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "not closed while it is on its way")
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 40000)))  # Turned away.
	var at := drive.vortex_tick() + 600 + idle
	_run(at + 1, at + idle + 1)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "closed once it has gone")


func test_flying_through_the_entry_rides_out_of_the_gate() -> void:
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	var id := ship.ship_id
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)
	drive.server_tick(drive.vortex_tick())
	var entry := _points_in(hyperspace)[0]
	var exit := _points_in(system)[0]
	var hazard: VortexHazard = entry.get_component(VortexHazard)
	var timeline: VortexTimeline = entry.get_component(VortexTimeline)
	var open_at := drive.vortex_tick() + timeline.ticks_for(&"open")
	ship.place(Transform3D(entry.global_basis, entry.global_transform * Vector3(50, 0, -hazard.transition_depth - 10)))
	ship.linear_velocity = -entry.global_basis.z * 500.0
	hazard.server_tick(open_at + 1)
	var arrived := system.get_ships()
	assert_eq(arrived.size(), 1, "out in the gate's system")
	assert_eq(hyperspace.get_ships().filter(func(s: Ship) -> bool: return not s.is_queued_for_deletion()).size(),
			0, "gone from hyperspace")
	if arrived.size() != 1:
		return
	var moved: Ship = arrived[0]
	assert_eq(moved.ship_id, id)
	assert_false(moved.ride_data.is_empty(), "riding out of the blue exit")
	var exit_hazard: VortexHazard = exit.get_component(VortexHazard)
	var local := exit.global_transform.affine_inverse() * moved.global_position
	assert_almost_eq(local, Vector3(50, 0, -exit_hazard.transition_depth), Vector3.ONE * 1.0)


func test_an_entry_in_hyperspace_with_no_pair_loses_the_ship() -> void:
	# Nowhere to come out: as a jump point with no hyperspace.
	var point: SpaceObject = Content.instantiate(&"b5:jump_point")
	hyperspace.add_object(point)
	var ship := _starfury(hyperspace, Vector3.ZERO)
	(point.get_component(JumpEntrance) as JumpEntrance).enter(ship, 1)
	assert_true(not is_instance_valid(ship) or ship.is_queued_for_deletion())
	assert_eq(system.get_ships().size(), 0)


func test_a_plain_blue_exit_makes_no_entry_in_hyperspace() -> void:
	# The wave director's and jump_exit's openings: ships made at the gate.
	drive.open(0, JumpVortex.Direction.EXIT)
	drive.server_tick(drive.vortex_tick())
	assert_eq(_points_in(hyperspace).size(), 0)
	assert_false(drive.is_inbound())


func test_a_ship_near_the_point_does_not_hold_an_opening_made_for_something_else() -> void:
	drive.open(0, JumpVortex.Direction.EXIT)  # Not for it: no entry in hyperspace.
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	var idle := roundi(control.idle_close_seconds / NetworkTime.ticktime)
	_run(2, drive.vortex_tick() + 600 + idle)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "closed when unused, as ever")


func test_a_ship_keeps_its_roll_against_the_vortex_through_a_jump() -> void:
	# Owner 2026-12-12: in with the narrow axis up, out with the narrow axis up
	# (the mouth is an ellipse: wide along Y, narrow along X).
	var ship := _starfury(hyperspace, POINT + Vector3(0, 0, 20000))
	_tick(1)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(2)
	drive.server_tick(drive.vortex_tick())
	var entry := _points_in(hyperspace)[0]
	var exit := _points_in(system)[0]
	var hazard: VortexHazard = entry.get_component(VortexHazard)
	var timeline: VortexTimeline = entry.get_component(VortexTimeline)
	var f := entry.global_basis
	# Nose in along -Z, its up along the narrow axis (X).
	ship.place(Transform3D(Basis(-f.y, f.x, f.z), entry.global_transform * Vector3(0, 0, -hazard.transition_depth - 10)))
	ship.linear_velocity = -f.z * 500.0
	hazard.server_tick(drive.vortex_tick() + timeline.ticks_for(&"open") + 1)
	var moved: Ship = system.get_ships()[0] if system.get_ships().size() == 1 else null
	assert_not_null(moved)
	if moved == null:
		return
	assert_almost_eq(moved.global_basis.y.dot(exit.global_basis.x), 1.0, 0.001, "up along the exit's narrow axis")
	assert_almost_eq(moved.global_basis.z.dot(-exit.global_basis.z), 1.0, 0.001, "nose out")


# --- Waiting at the beacon -----------------------------------------------------
# A ship that reaches the beacon while the gate can't open hears why by comms
# (Ship.comms._receive_comms_reply, as a refused request in normal space), and again
# each WAIT_NOTICE_SECONDS while it waits, not every tick.

## A Starfury with a connected player aboard, playing on this machine (peer 1),
## 20 km out; [method _arrive] brings it in.
func _crewed(at := POINT + Vector3(0, 0, 20000)) -> Ship:
	var ship := _starfury(hyperspace, at)
	var pilot := ship.spawn_crew(Character.pilot_data("Pilot", 0, 1, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	return ship


## Watches [param ship] 20 km out at [param tick], then within range at tick + 1.
func _arrive(ship: Ship, tick: int, offset := Vector3(0, 0, 9000)) -> void:
	_tick(tick)
	ship.place(Transform3D(Basis(), POINT + offset))
	_tick(tick + 1)


func _recharging_from(tick: int) -> void:
	drive.open(0)
	drive.close(tick)


func test_a_ship_waiting_while_the_gate_recharges_hears_why() -> void:
	# Before: no refusal reached a ship in hyperspace; it waited, not knowing.
	_recharging_from(1)
	var ship := _crewed()
	_arrive(ship, 2)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "still recharging")
	assert_string_contains(ship.comms.reply, "recharging")
	assert_string_contains(ship.comms.reply, "ready in 2:00", "2 min less two ticks, rounded up")
	assert_true(CommsReplyLabel.shows(ship, ship.comms.reply_usec + 1000))


func test_the_clock_counts_in_minutes_and_rounds_up_to_five_seconds() -> void:
	assert_eq(JumpGateControl.wait_clock(120), "2:00")
	assert_eq(JumpGateControl.wait_clock(72), "1:15")
	assert_eq(JumpGateControl.wait_clock(1), "0:05")


func test_the_wait_is_told_again_only_after_a_while() -> void:
	_recharging_from(1)
	var ship := _crewed()
	_arrive(ship, 2)
	var first := ship.comms.reply
	ship.comms.reply = ""
	var every := roundi(JumpGateControl.WAIT_NOTICE_SECONDS / NetworkTime.ticktime)
	_run(4, 2 + every)
	assert_eq(ship.comms.reply, "", "not every tick")
	_run(3 + every, 3 + every)
	assert_ne(ship.comms.reply, "", "again while it still waits, so the HUD line stays up")
	assert_ne(ship.comms.reply, first, "with the clock gone down")
	assert_true(every * NetworkTime.ticktime * 1e6 <= CommsReplyLabel.SHOW_USEC,
			"told again before the HUD line goes")


func test_a_ship_waiting_while_the_gate_is_busy_hears_why() -> void:
	drive.open(0)  # Opening for a ship going in, in its system.
	var ship := _crewed()
	_arrive(ship, 1)
	assert_eq(drive.direction(), JumpVortex.Direction.ENTRY, "not opened for it")
	assert_string_contains(ship.comms.reply, "busy")


func test_a_ship_it_opens_for_hears_nothing() -> void:
	var ship := _crewed()
	_arrive(ship, 1)
	assert_eq(drive.target, TimedEffect.Target.OPEN)
	assert_eq(ship.comms.reply, "", "the vortex opening says it")


func test_every_ship_waiting_hears_not_only_the_nearest() -> void:
	_recharging_from(1)
	var near := _crewed()
	var far := _crewed(POINT + Vector3(0, 20000, 0))
	_tick(2)
	near.place(Transform3D(Basis(), POINT + Vector3(0, 0, 5000)))
	far.place(Transform3D(Basis(), POINT + Vector3(0, 9000, 0)))
	_tick(3)
	assert_string_contains(near.comms.reply, "recharging")
	assert_string_contains(far.comms.reply, "recharging")


func test_once_recharged_it_opens_and_says_no_more() -> void:
	_recharging_from(1)
	var ship := _crewed()
	_arrive(ship, 2)
	var ready := 1 + drive.recharge_ticks()
	ship.comms.reply = ""
	_run(ready, ready)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "opens as soon as it can")
	assert_eq(drive.direction(), JumpVortex.Direction.EXIT)
	assert_eq(ship.comms.reply, "")


func test_a_ship_that_turned_away_and_came_back_is_told_at_once() -> void:
	_recharging_from(1)
	var ship := _crewed()
	_arrive(ship, 2)
	ship.comms.reply = ""
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 20000)))
	_tick(4)
	ship.place(Transform3D(Basis(), POINT + Vector3(0, 0, 9000)))
	_tick(5)
	assert_string_contains(ship.comms.reply, "recharging")
