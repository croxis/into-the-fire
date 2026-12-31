extends GutTest
## Routes over several beacons (#109): the shortest way over the beams.

## 1 - 2 - 3 in line, 4 above 2 joined to 1 and 3, 5 on its own.
const PLACES := {1: Vector3.ZERO, 2: Vector3(100, 0, 0), 3: Vector3(200, 0, 0), 4: Vector3(100, 90, 0),
		5: Vector3(0, 0, 900)}
var beams := PackedInt64Array([1, 2, 2, 3, 1, 4, 4, 3])


func test_it_goes_by_the_beacon_between_when_no_beam_goes_straight() -> void:
	assert_eq(BeamRoutes.find(PLACES, beams, 1, 3), PackedInt64Array([1, 2, 3]))
	assert_eq(BeamRoutes.find(PLACES, beams, 3, 1), PackedInt64Array([3, 2, 1]))
	assert_eq(BeamRoutes.length_of(PLACES, PackedInt64Array([1, 2, 3])), 200.0)


func test_the_shortest_not_the_fewest_beams() -> void:
	var places := {1: Vector3.ZERO, 2: Vector3(10, 0, 0), 3: Vector3(20, 0, 0), 4: Vector3(30, 0, 0), 5: Vector3(15, 900, 0)}
	assert_eq(BeamRoutes.find(places, PackedInt64Array([1, 5, 5, 4, 1, 2, 2, 3, 3, 4]), 1, 4), PackedInt64Array([1, 2, 3, 4]))


func test_a_lost_beacon_means_another_way() -> void:
	var left := PLACES.duplicate()
	left.erase(2)
	assert_eq(BeamRoutes.find(left, beams, 1, 3), PackedInt64Array([1, 4, 3]))


func test_no_way_there_and_already_there() -> void:
	assert_eq(BeamRoutes.find(PLACES, beams, 1, 5).size(), 0)
	assert_eq(BeamRoutes.find(PLACES, beams, 1, 99).size(), 0)
	assert_eq(BeamRoutes.find(PLACES, beams, 1, 1), PackedInt64Array([1]))


func test_the_nearest_beam() -> void:
	assert_eq(BeamRoutes.nearest_beam(PLACES, beams, Vector3(150, 5, 0)), PackedInt64Array([2, 3]))
	assert_eq(BeamRoutes.nearest_beam(PLACES, PackedInt64Array(), Vector3.ZERO).size(), 0)
