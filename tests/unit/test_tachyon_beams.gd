extends GutTest
## Tachyon beams (owner's hyperspace design, 2026-12-05; built 2026-12-12): nav
## beacons are joined by beams, each beacon to its nearest few
## (TachyonBeams.LINKS). A beam's signal falls off with the square of the
## distance from its line and is received up to TachyonBeams.REACH_M from it by a
## sensor's tachyon channel (Sensor.tachyon_sensitive), whatever hyperspace does
## to the other channels. A ship that picks up a beam detects the beacons at
## both its ends: on the beam from Ran, Sol shows on the HUD. So does a ship
## anywhere in the halo of one of them (owner, 2026-12-28).

const RAN := Vector3.ZERO
const SOL := Vector3(-100000, 0, 0)  # 100 km: the middle is outside both halos.
const MIDDLE := Vector3(-50000, 0, 0)

var galaxy: Galaxy
var hyperspace: System


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	_system("Ran", RAN)
	_system("Sol", SOL)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)


func _system(title: String, point: Vector3) -> System:
	var s: System = load("res://systems/system_template.tscn").instantiate()
	s.display_name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	return s


func _beacon(title: String) -> SpaceObject:
	return hyperspace.get_node("ships/%s Beacon" % title) as SpaceObject


func _starfury(at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	hyperspace.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	return ship


func test_beacons_are_joined_by_a_beam() -> void:
	NavBeacons.place_all(galaxy)
	var beams := hyperspace.beams.list()
	assert_eq(beams.size(), 1)
	if beams.size() != 1:
		return
	assert_has(beams[0], _beacon("Ran"))
	assert_has(beams[0], _beacon("Sol"))


func test_on_the_beam_both_ends_are_detected() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE + Vector3(0, 2900, 0))  # 50 km from each: outside both halos.
	assert_true(ship.sensor_check(_beacon("Sol")), "2.9 km off the beam")
	assert_true(ship.sensor_check(_beacon("Ran")))


func test_off_the_beam_neither_is() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE + Vector3(0, 3100, 0))
	assert_false(ship.sensor_check(_beacon("Sol")), "3.1 km off: past the 3 km a sensitivity of 1 reaches")
	assert_false(ship.sensor_check(_beacon("Ran")))


func test_a_better_tachyon_sensor_holds_the_beam_further_out() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE + Vector3(0, 5500, 0))
	assert_false(ship.sensor_check(_beacon("Sol")))
	ship.sensor = ship.sensor.duplicate()
	ship.sensor.tachyon_sensitive = 4.0  # Twice the reach: 6 km.
	assert_true(ship.sensor_check(_beacon("Sol")))


func test_without_a_tachyon_channel_only_a_halo_finds_beacons() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE)
	ship.sensor = ship.sensor.duplicate()
	ship.sensor.tachyon_sensitive = 0.0
	assert_false(ship.sensor_check(_beacon("Sol")), "right on the beam, but blind to tachyons")
	ship.place(Transform3D(Basis(), SOL + Vector3(1000, 0, 0)))
	assert_true(ship.sensor_check(_beacon("Sol")), "the halo still works")
	assert_true(ship.sensor_check(_beacon("Ran")), "and tells of the beacons joined to it")


func test_in_a_halo_the_beacons_joined_to_it_are_detected() -> void:
	# As coming out of Sol's gate in the Sandbox: the exit faces the nearest
	# beacon (Proxima), so the ship is soon off the beam to Ran.
	_system("Proxima", SOL + Vector3(0, 0, 60000))
	NavBeacons.place_all(galaxy)
	var ship := _starfury(SOL + Vector3(0, 0, 10000))  # 10 km off the beam to Ran.
	assert_true(ship.sensor_check(_beacon("Proxima")), "on its beam")
	assert_true(ship.sensor_check(_beacon("Ran")), "in Sol's halo, and joined to Sol")
	ship.place(Transform3D(Basis(), SOL + Vector3(0, 29900, 0)))
	assert_true(ship.sensor_check(_beacon("Ran")), "at the halo's edge")
	ship.place(Transform3D(Basis(), SOL + Vector3(0, 30100, 0)))
	assert_false(ship.sensor_check(_beacon("Ran")), "out of the halo and off the beam")


func test_a_halo_tells_nothing_of_beacons_not_joined_to_it() -> void:
	NavBeacons.place_all(galaxy)
	hyperspace.beams.list().clear()
	var ship := _starfury(SOL + Vector3(1000, 0, 0))
	assert_true(ship.sensor_check(_beacon("Sol")))
	assert_false(ship.sensor_check(_beacon("Ran")), "no beam from Sol to Ran")


func test_past_a_beams_end_it_fades_with_distance_from_the_beacon() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(SOL + Vector3(-40000, 0, 0))  # On the line, 40 km beyond Sol.
	assert_false(ship.sensor_check(_beacon("Ran")), "the beam ends at Sol")
	ship.place(Transform3D(Basis(), SOL + Vector3(-35000, 0, 0)))
	assert_false(ship.sensor_check(_beacon("Sol")), "35 km past it: out of the halo too")


func test_a_beam_reveals_only_its_own_beacons() -> void:
	_system("Far", Vector3(0, 0, 400000))
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE)
	assert_true(ship.sensor_check(_beacon("Sol")))
	assert_false(ship.sensor_check(_beacon("Far")), "not on a beam to Far")


func test_each_beacon_links_to_its_nearest() -> void:
	var beams := TachyonBeams.new()
	var at := [Vector3.ZERO, Vector3(10, 0, 0), Vector3(30, 0, 0), Vector3(1000, 0, 0)]
	var beacons: Array[SpaceObject] = []
	for p: Vector3 in at:
		var b := SpaceObject.new()
		add_child_autofree(b)
		b.global_position = p
		beacons.append(b)
	beams.connect_nearest(beacons, 1)
	# 0-1, 1-0 (the same beam), 2-1, 3-2.
	assert_eq(beams.list().size(), 3)
	assert_true(beams.joined(beacons[0], beacons[1]))
	assert_true(beams.joined(beacons[1], beacons[2]))
	assert_true(beams.joined(beacons[3], beacons[2]))
	assert_false(beams.joined(beacons[0], beacons[3]))


func _beacons_at(at: Array[Vector3]) -> Array[SpaceObject]:
	var beacons: Array[SpaceObject] = []
	for p in at:
		var b := SpaceObject.new()
		add_child_autofree(b)
		b.global_position = p
		beacons.append(b)
	return beacons


## A point [param km] out from the origin, [param degrees] round from +X.
func _round(degrees: float, km: float) -> Vector3:
	return Vector3(km * 1000.0, 0, 0).rotated(Vector3.UP, deg_to_rad(degrees))


func test_by_default_each_beacon_links_to_its_three_nearest() -> void:
	var beams := TachyonBeams.new()
	# Round a middle one, too far apart in angle for the 20 degree rule to cut any.
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 10), _round(90, 11), _round(180, 12), _round(270, 13)])
	beams.connect_nearest(beacons)
	for i in [1, 2, 3]:
		assert_true(beams.joined(beacons[0], beacons[i]), "0 to %d" % i)
	assert_true(beams.joined(beacons[0], beacons[4]), "not among 0's nearest three, but 0 is among 4's")


func test_of_two_beams_close_in_angle_the_longer_is_dropped() -> void:
	var beams := TachyonBeams.new()
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 10), _round(19, 20)])
	beams.connect_nearest(beacons)
	assert_true(beams.joined(beacons[0], beacons[1]))
	assert_false(beams.joined(beacons[0], beacons[2]), "19 degrees from the shorter beam to 1")
	assert_true(beams.joined(beacons[1], beacons[2]), "still reached by way of 1")


func test_beams_twenty_degrees_apart_are_both_kept() -> void:
	var beams := TachyonBeams.new()
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 10), _round(21, 10.5)])
	beams.connect_nearest(beacons)
	assert_true(beams.joined(beacons[0], beacons[2]))


func test_the_angle_counts_at_either_end_of_a_beam() -> void:
	var beams := TachyonBeams.new()
	# 0-2 is 21 degrees from 0-1 at 0, but under 19 from the shorter 2-1 at 2.
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 10), _round(21, 20)])
	beams.connect_nearest(beacons)
	assert_false(beams.joined(beacons[0], beacons[2]))


func test_a_dropped_beam_cuts_no_other() -> void:
	var beams := TachyonBeams.new()
	# 0-2 goes (15 degrees off 0-1), so it cannot cut 0-3, 15 degrees further round.
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 10), _round(15, 20), _round(30, 30)])
	beams.connect_nearest(beacons)
	assert_false(beams.joined(beacons[0], beacons[2]))
	assert_true(beams.joined(beacons[0], beacons[3]))


func test_the_twenty_degree_rule_leaves_no_beacon_cut_off() -> void:
	var beams := TachyonBeams.new()
	# Two tight pairs far apart: neither picks the other with one pick each.
	var beacons := _beacons_at([Vector3.ZERO, _round(0, 1), _round(0, 100), _round(0, 101)])
	beams.connect_nearest(beacons, 1)
	assert_eq(beams.list().size(), 3)
	assert_true(beams.joined(beacons[1], beacons[2]), "the shortest way between the pairs")


func test_a_freed_beacon_reveals_nothing() -> void:
	NavBeacons.place_all(galaxy)
	var ship := _starfury(MIDDLE)
	var ran := _beacon("Ran")
	hyperspace.get_node("ships").remove_child(ran)
	ran.free()
	assert_false(ship.sensor_check(_beacon("Sol")), "its beam went with it")


func test_testbox_has_no_beam_from_ran_to_proxima() -> void:
	var box: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(box)
	box.scenario_id = &"b5:testbox"
	assert_true(box.start_new_world())
	var beams := box.zones.hyperspace().beams
	var at := box.zones.hyperspace().get_node("ships")
	var sol := at.get_node("Sol Beacon") as SpaceObject
	var ran := at.get_node("Epsilon Eridani Beacon") as SpaceObject
	var proxima := at.get_node("Proxima Beacon") as SpaceObject
	assert_eq(beams.list().size(), 2)
	assert_true(beams.joined(sol, ran))
	assert_true(beams.joined(sol, proxima))
	assert_false(beams.joined(ran, proxima), "19 degrees from the shorter beam to Sol")
