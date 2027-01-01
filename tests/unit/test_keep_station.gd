extends GutTest
## The Raider carrier's helmsman keeps it in place in hyperspace, against the
## current and 18 km from the beacon, clear of its vortices (owner, 2026-12-22; KeepOffBeacons,
## AiPilot.keep_station). A ship that launches within the beacon's 10 km can't open the gate.

const Ticks := preload("res://tests/unit/ticks.gd")
const KeepOff := preload("res://ai/tasks/crew/keep_off_beacons.gd")

var galaxy: Galaxy
var hyperspace: System
var carrier: Ship
var sol: Vector3
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.start_new_world()  # The Sandbox, the default.
	hyperspace = galaxy.zones.hyperspace()
	for ship in hyperspace.get_ships():
		if ship.faction and ship.faction.resource_name == "Raiders":
			carrier = ship
	# Without a commander's order (CommanderProwl), near a beacon.
	carrier.faction.doctrine = carrier.faction.doctrine.duplicate()
	carrier.faction.doctrine.raid_fighters = 0
	carrier.place(Transform3D(carrier.global_basis, Vector3(13092, 12006, -2911)))
	sol = galaxy.zones.system_for_content(&"b5:sol_system").hyperspace_point


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _fly(seconds: float) -> void:
	await Ticks.run(int(seconds * 60.0), 0, 4)


func test_it_waits_outside_the_gates_range_and_keeps_there() -> void:
	var start := carrier.global_position
	assert_between(start.distance_to(sol), 17_500.0, 18_500.0)
	var heading := -carrier.global_basis.z
	await _fly(40.0)
	gut.p("moved %.1f m, %.2f m/s, turned %.2f deg" % [carrier.global_position.distance_to(start),
			carrier.linear_velocity.length(), rad_to_deg(heading.angle_to(-carrier.global_basis.z))])
	assert_lt(carrier.global_position.distance_to(start), 200.0, "the current doesn't carry it off")
	assert_lt(rad_to_deg(heading.angle_to(-carrier.global_basis.z)), 5.0, "its bay stays where it was")


func test_carried_off_it_comes_back() -> void:
	# As a current does over some minutes: here at once. Nobody at the helm, it
	# would be 1.2 km away.
	await _fly(3.0)
	var start := carrier.global_position
	carrier.linear_velocity += Vector3(12, 12, 10)
	await _fly(40.0)
	gut.p("%.1f m off, %.2f m/s" % [carrier.global_position.distance_to(start), carrier.linear_velocity.length()])
	assert_lt(carrier.global_position.distance_to(start), 200.0)


func test_a_helmsman_back_in_the_seat_holds_where_the_ship_is_now() -> void:
	# Someone else flew it elsewhere meanwhile.
	await wait_seconds(1.5)  # Pilots think once a second.
	await _fly(3.0)
	var console := carrier.get_node("Consoles/Helm") as Console
	var pilot := console.occupant
	assert_true(pilot.ai_pilot.station().is_finite(), "it holds here first")
	console.vacate(pilot)
	var way := (carrier.global_position - sol).normalized()
	carrier.place(Transform3D(carrier.global_basis, sol + way * 40_000.0))
	assert_true(console.occupy(pilot))
	await wait_seconds(1.5)
	await _fly(3.0)
	assert_almost_eq(pilot.ai_pilot.station().distance_to(sol), 40_000.0, 100.0)


func test_too_near_a_beacon_it_picks_a_place_further_out() -> void:
	var way := (carrier.global_position - sol).normalized()
	assert_almost_eq(KeepOff.clear_of_beacons(sol + way * 9000.0, hyperspace).distance_to(sol), 18_000.0, 1.0)
	var far := sol + way * 40_000.0
	assert_eq(KeepOff.clear_of_beacons(far, hyperspace), far, "anywhere further is fine")


func test_pushed_in_it_flies_back_out() -> void:
	var way := (carrier.global_position - sol).normalized()
	carrier.place(Transform3D(carrier.global_basis, sol + way * 16_500.0))
	carrier.get_node("Consoles/Helm").occupant.ai_pilot.stop()
	await _fly(150.0)
	gut.p("%.0f m from the beacon, %.1f m/s" % [carrier.global_position.distance_to(sol), carrier.linear_velocity.length()])
	assert_almost_eq(carrier.global_position.distance_to(sol), 18_000.0, 300.0)
	assert_lt(carrier.linear_velocity.length(), 10.0, "and it settles there")
