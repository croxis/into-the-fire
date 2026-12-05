extends GutTest
## VortexApproach: where a ship flying straight on meets a jump vortex (owner,
## 2026-12-05: pilots must know to avoid its walls). The jump point's origin is
## the middle of its mouth; the cone runs along -Z.

const RADIUS := 10.0
const HORIZON := 30.0

var galaxy: Galaxy
var hazard: VortexHazard


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	var point: SpaceObject = Content.instantiate(&"b5:jump_point")
	system.add_object(point)
	hazard = point.get_component(VortexHazard)


func _predict(at: Vector3, velocity: Vector3) -> Dictionary:
	return VortexApproach.predict(hazard, at, velocity, RADIUS, HORIZON)


func test_straight_down_the_middle_is_safe() -> void:
	var p := _predict(Vector3(0, 0, 2000), Vector3(0, 0, -200))
	assert_almost_eq(p.crosses, 10.0, 0.001)
	assert_almost_eq(p.at, Vector3.ZERO, Vector3.ONE * 0.001)
	assert_true(p.safe)
	assert_eq(p.wall, INF)


func test_coming_in_at_an_angle_through_the_mouth_is_safe() -> void:
	var p := _predict(Vector3(-1000, 300, 1000), Vector3(100, -30, -100))
	assert_almost_eq(p.at, Vector3.ZERO, Vector3.ONE * 0.001)
	assert_true(p.safe, "the ride in smooths the angle out (slice 1c)")


func test_crossing_on_the_rim_touches_the_wall() -> void:
	var p := _predict(Vector3(hazard.mouth_width, 0, 1000), Vector3(0, 0, -100))
	assert_false(p.safe)
	assert_lt(p.wall, p.crosses + 0.01, "the wall first")


func test_crossing_within_the_margin_of_the_rim_is_warned_though_the_wall_is_missed() -> void:
	var x := hazard.mouth_width - RADIUS - VortexApproach.MARGIN / 2.0
	var p := _predict(Vector3(x, 0, 1000), Vector3(0, 0, -100))
	assert_eq(p.wall, INF, "clear of the wall")
	assert_false(p.safe, "but closer to the rim than the margin")


func test_the_window_is_taller_than_wide_as_the_mouth() -> void:
	# Mouth 1324 m across, 1782 m up: 1500 m up is inside, 1500 m across isn't.
	assert_true(_predict(Vector3(0, 1500, 1000), Vector3(0, 0, -100)).safe)
	assert_false(_predict(Vector3(1500, 0, 1000), Vector3(0, 0, -100)).safe)


func test_the_window_is_the_mouth_inset_by_radius_and_margin() -> void:
	var half := VortexApproach.window(hazard, RADIUS)
	assert_lt(half.x, hazard.mouth_width - RADIUS - VortexApproach.MARGIN + 0.001)
	assert_gt(half.x, hazard.mouth_width - (RADIUS + VortexApproach.MARGIN) * 1.01)
	assert_true(VortexApproach.in_window(hazard, Vector3(0, half.y - 1.0, 0), RADIUS))
	assert_false(VortexApproach.in_window(hazard, Vector3(0, half.y + 1.0, 0), RADIUS))


func test_passing_wide_of_the_mouth_crosses_its_plane_outside_and_misses_the_wall() -> void:
	# Crossing the mouth's plane well outside the rim, then on beside the cone.
	var p := _predict(Vector3(5000, 0, 1000), Vector3(0, 0, -100))
	assert_false(p.safe)
	assert_almost_eq(p.at, Vector3(5000, 0, 0), Vector3.ONE * 0.001)


func test_flying_away_never_crosses() -> void:
	var p := _predict(Vector3(0, 0, 2000), Vector3(0, 0, 100))
	assert_eq(p.crosses, INF)
	assert_eq(p.at, Vector3.INF)
	assert_eq(p.wall, INF)


func test_too_far_to_cross_within_the_horizon() -> void:
	var p := _predict(Vector3(0, 0, 20000), Vector3(0, 0, -100))
	assert_eq(p.crosses, INF)


func test_flying_into_the_side_of_the_cone_warns_of_the_wall() -> void:
	# Beside the cone, 3 km deep, heading straight at its axis.
	var p := _predict(Vector3(2000, 0, -3000), Vector3(-100, 0, 0))
	assert_eq(p.crosses, INF, "never through the mouth")
	assert_false(p.safe)
	# The wall at 3 km deep is (1 - 3000/13330) of the mouth's radius out.
	var wall_x := hazard.mouth_width * (1.0 - 3000.0 / hazard.length)
	assert_almost_eq(p.wall, (2000.0 - wall_x - RADIUS) / 100.0, 0.2)


func test_flying_into_the_back_of_the_cone_warns_of_the_wall() -> void:
	var p := _predict(Vector3(0, 0, -hazard.length - 1000), Vector3(0, 0, 100))
	assert_almost_eq(p.wall, (1000.0 - RADIUS) / 100.0, 0.1)


func test_a_ship_already_inside_is_left_to_its_ride() -> void:
	var p := _predict(Vector3(0, 0, -1000), Vector3(0, 0, -100))
	assert_true(p.inside)
	assert_eq(p.wall, INF)


func test_standing_still_outside_is_harmless() -> void:
	var p := _predict(Vector3(0, 0, 1000), Vector3.ZERO)
	assert_eq(p.crosses, INF)
	assert_eq(p.wall, INF)
