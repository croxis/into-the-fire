extends GutTest
## Where the star map draws stars in its three views (#109).

## The stars of issue 108's test, light years: real places, near ones and very far ones.
const STARS := {1: Vector3.ZERO, 2: Vector3(9.3, 11, -13.5), 3: Vector3(6.2, 8.3, -1.7), 4: Vector3(-43.8, -16.1, -34.8),
		5: Vector3(-1.5, -1.2, -3.8), 6: Vector3(5.7, -3.2, -9.9), 7: Vector3(10.3, 5, -3.3), 8: Vector3(7.8, 24.8, 3.2),
		9: Vector3(84.4, 687.3, -3.6), 10: Vector3(204.7, 1965.6, -41.5), 11: Vector3(61.7, 733.2, -25),
		12: Vector3(-1.6, 8.1, -2.5), 13: Vector3(-6.4, 0.4, -13.7), 14: Vector3(-28.8, -19.4, 12.1),
		15: Vector3(-190.9, -457.6, -246.5), 16: Vector3(3.1, -19.3, 15.7), 17: Vector3(643.3, -757.1, 1003.3)}
var beams := PackedInt64Array([1, 5, 7, 3, 3, 12, 1, 12, 12, 5, 5, 6, 1, 3, 13, 5, 7, 6, 7, 2, 2, 3, 13, 6, 12, 13,
		2, 6, 3, 8, 8, 12, 1, 16, 16, 6, 14, 16, 14, 5, 13, 4, 4, 14, 9, 11, 4, 15, 8, 9, 2, 11, 10, 11, 16, 17])


## The closest two stars are drawn, as a share of the picture's longer side.
func _closest(at: Dictionary) -> float:
	var box := Rect2(at[1], Vector2.ZERO)
	var least := INF
	for a in at:
		box = box.expand(at[a])
		for b in at:
			if a < b:
				least = minf(least, at[a].distance_to(at[b]))
	return least / maxf(box.size.x, box.size.y)


func test_true_distances_keep_their_proportions() -> void:
	var at := StarMapLayout.flat(STARS)
	assert_almost_eq(at[3], Vector2(6.2, -8.3), Vector2.ONE * 1e-4)


func test_far_stars_leave_near_ones_apart_when_compressed() -> void:
	assert_lt(_closest(StarMapLayout.flat(STARS)), 0.002, "what the compressed view is for")
	assert_gt(_closest(StarMapLayout.compressed(STARS)), 0.05)


func test_compressed_another_star_hardly_moves_the_rest() -> void:
	var fewer := STARS.duplicate()
	fewer.erase(14)
	var with := StarMapLayout.compressed(STARS)
	var without := StarMapLayout.compressed(fewer)
	for id in fewer:
		assert_lt(with[id].distance_to(without[id]), 0.8, "star %d, on a map 13 across" % id)


func test_transit_gives_each_star_a_place_of_its_own_and_no_beam_runs_through_one() -> void:
	var began := Time.get_ticks_msec()
	var at := StarMapLayout.transit(STARS, beams)
	gut.p("laid out in %d ms" % (Time.get_ticks_msec() - began))
	var used := {}
	for id in at:
		used[at[id]] = true
	assert_eq(used.size(), STARS.size())
	var through := 0
	for i in range(0, beams.size(), 2):
		var line := StarMapLayout.bend(at[beams[i]], at[beams[i + 1]])
		for id in at:
			if id != beams[i] and id != beams[i + 1] and StarMapLayout._touches(line, at[id]):
				through += 1
	assert_eq(through, 0)
	assert_eq(StarMapLayout.transit(STARS, beams), at, "the same each time")


func test_transit_beams_are_level_upright_or_at_45_degrees() -> void:
	var line := StarMapLayout.bend(Vector2.ZERO, Vector2(5, -2))
	assert_eq(line, PackedVector2Array([Vector2.ZERO, Vector2(2, -2), Vector2(5, -2)]))


func test_every_view_copes_with_one_star_and_with_none() -> void:
	for view: int in StarMapLayout.View.values():
		assert_eq(StarMapLayout.place(view, {}, PackedInt64Array()).size(), 0)
		assert_eq(StarMapLayout.place(view, {1: Vector3.ZERO}, PackedInt64Array()).size(), 1)
		assert_true(StarMapLayout.place(view, {1: Vector3.ZERO, 2: Vector3.ZERO}, PackedInt64Array([1, 2]))[2].is_finite())
