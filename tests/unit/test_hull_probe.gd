extends GutTest
## HullProbe.fraction against the plain, allocating way of asking Jolt (the
## query dictionaries 4.7 had; kept here as the reference), so reusing the
## query and result objects (4.8 `_into` queries) can't change a hit.

const SystemScene := preload("res://systems/system_template.tscn")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = SystemScene.instantiate()
	add_child_autofree(system)
	stepper.add_zone(system)


## How far along a to b (0 to 1) a sphere of [param radius] first touches
## something in [param space], INF when it doesn't: cast_motion, then
## get_rest_info where it stopped; radius 0 is a ray.
static func _reference(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, radius: float) -> float:
	if radius <= 0.0:
		var ray := PhysicsRayQueryParameters3D.create(a, b)
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			return INF
		return a.distance_to(hit.position) / maxf(a.distance_to(b), 1e-9)
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis(), a)
	query.motion = b - a
	var reach := space.cast_motion(query)
	if reach.size() < 2 or reach[0] >= 1.0:
		return INF
	query.transform.origin = a + (b - a) * reach[1]
	query.motion = Vector3.ZERO
	if space.get_rest_info(query).is_empty():
		return INF
	return reach[1]


func test_it_agrees_with_the_plain_queries_on_many_stretches() -> void:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	await get_tree().physics_frame
	var probe := HullProbe.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 48
	var hits := 0
	var misses := 0
	for i in 300:
		var radius: float = [0.0, 0.5, 1.5][i % 3]
		var a := Vector3(rng.randf_range(-30, 30), rng.randf_range(-30, 30), rng.randf_range(-30, 30))
		var b := Vector3(rng.randf_range(-30, 30), rng.randf_range(-30, 30), rng.randf_range(-30, 30))
		var got := probe.fraction(ship, a, b, radius, 1)
		var want := _reference(probe._state, a, b, radius)
		if is_inf(want):
			misses += 1
			assert_eq(got, INF, "miss %d (radius %s)" % [i, radius])
		else:
			hits += 1
			assert_almost_eq(got, want, 1e-9, "hit %d (radius %s)" % [i, radius])
	assert_gt(hits, 20, "the stretches do hit the hull")
	assert_gt(misses, 20, "and miss it")


func test_an_empty_stretch_hits_nothing() -> void:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	await get_tree().physics_frame
	var probe := HullProbe.new()
	assert_eq(probe.fraction(ship, Vector3.ONE, Vector3.ONE, 0.5, 1), INF)
