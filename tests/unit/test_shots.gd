extends GutTest
## Weapons netcode, slice W2: shots fly on ticks in a straight line, and the
## server checks each tick's stretch of their path against hulls.

const Ticks := preload("res://tests/unit/ticks.gd")
const SystemScene := preload("res://systems/system_template.tscn")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = SystemScene.instantiate()
	add_child_autofree(system)
	stepper.add_zone(system)


func _starfury(at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))  # Into physics now: a set position reaches it next frame.
	return ship


func _gun(ship: Ship) -> Gun:
	return ship.get_node("Guns").get_child(0) as Gun


func test_a_shot_flies_in_a_straight_line_on_ticks() -> void:
	var shot := Shot.new(Vector3(1, 2, 3), Vector3(0, 0, -600), 100, 20.0)
	assert_eq(shot.position_at(100), Vector3(1, 2, 3))
	assert_almost_eq(shot.position_at(160), Vector3(1, 2, -597), Vector3.ONE * 1e-6, "600 m/s for a second")
	assert_almost_eq(shot.position_at(130.5), Vector3(1, 2, -302), Vector3.ONE * 1e-6, "between ticks too")


func test_a_gun_fires_a_shot_forward_from_its_muzzle() -> void:
	var ship := _starfury(Vector3.ZERO)
	ship.linear_velocity = Vector3(0, 0, -100)
	var gun := _gun(ship)
	gun.fire_at(10)
	assert_eq(system.shots.count(), 1)
	var shot: Shot = system.shots.all()[0]
	assert_eq(shot.origin, gun.global_position)
	var forward := -ship.global_basis.z  # The ship's forward: its pilot camera looks along -z.
	assert_almost_eq(shot.velocity.normalized(), (forward * gun.speed + ship.linear_velocity).normalized(),
			Vector3.ONE * 1e-3, "out of the ship's nose, keeping the ship's own velocity")
	assert_eq(shot.shooter, ship)


func test_a_shot_hits_a_ship_in_its_path() -> void:
	var shooter := _starfury(Vector3.ZERO)
	var target := _starfury(Vector3(_gun(shooter).global_position.x, _gun(shooter).global_position.y, -300))
	var gun := _gun(shooter)
	gun.speed = 3000.0  # 50 m a tick: there in about 6 ticks.
	var health := target.health
	await Ticks.run(1)  # Let the physics space know both hulls.
	gun.fire_at(1)
	await Ticks.run(12, 2)
	assert_lt(target.health, health, "hit")
	assert_eq(system.shots.count(), 0, "a shot that hits is gone")


func test_a_shot_never_hits_its_own_ship() -> void:
	var shooter := _starfury(Vector3.ZERO)
	var health := shooter.health
	await Ticks.run(1)
	_gun(shooter).fire_at(1)
	await Ticks.run(5, 2)
	assert_eq(shooter.health, health)
	assert_eq(system.shots.count(), 1, "still flying")


func test_a_shot_expires() -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3(0, 0, -10), 0, 20.0)
	system.shots.add(shot)
	system.shots.step(Shot.LIFETIME_TICKS - 1)
	assert_eq(system.shots.count(), 1)
	system.shots.step(Shot.LIFETIME_TICKS)
	assert_eq(system.shots.count(), 0)


func test_damage_falls_off_with_time_in_flight() -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 20.0)
	assert_eq(shot.damage_at(0), 20.0)
	assert_lt(shot.damage_at(300), 20.0, "as the old bolts did: damage / (1 + 0.2 x seconds)")
	assert_almost_eq(shot.damage_at(300), 20.0 / 2.0, 1e-6)


func test_only_the_server_decides_hits() -> void:
	var field := ShotField.new(system, false)  # A client's: draws shots, never hits.
	var shooter := _starfury(Vector3.ZERO)
	var target := _starfury(Vector3(0, 0, -100))
	var health := target.health
	field.add(Shot.new(Vector3(0, 0, -50), Vector3(0, 0, -3000), 0, 20.0, shooter))
	await Ticks.run(1)
	field.step(1)
	field.step(2)
	assert_eq(target.health, health)


func test_a_bolt_grows_as_it_flies() -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 20.0)
	shot.radius = 0.5
	shot.growth = 0.5
	assert_eq(shot.radius_at(0), 0.5)
	assert_almost_eq(shot.radius_at(120), 1.0, 1e-6, "twice the size after 2 s at 0.5 a second")


func test_a_bolt_weakens_as_it_grows() -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 0, 20.0)
	shot.growth = 0.5
	assert_almost_eq(shot.damage_at(120), 10.0, 1e-6, "twice the size, half the damage: dissipating")


func test_a_gun_gives_its_shot_its_bolt_size() -> void:
	var ship := _starfury(Vector3.ZERO)
	var gun := _gun(ship)
	gun.bolt_radius = 0.7
	gun.growth = 0.3
	gun.fire_at(1)
	var shot: Shot = system.shots.all()[0]
	assert_eq(shot.radius, 0.7)
	assert_eq(shot.growth, 0.3)


func test_a_grown_bolt_hits_what_a_thin_one_would_pass() -> void:
	var target := _starfury(Vector3(0, 0, -300))
	var beside := target.visual_radius() + 2.0  # A line this far to the side misses the hull.
	await Ticks.run(1)
	var thin := Shot.new(Vector3(beside, 0, -100), Vector3(0, 0, -3000), 1, 20.0)
	var wide := Shot.new(Vector3(-beside, 0, -100), Vector3(0, 0, -3000), 1, 20.0)
	wide.radius = beside + target.visual_radius()  # Wide enough to take in the whole hull.
	system.shots.add(thin)
	system.shots.add(wide)
	var health := target.health
	await Ticks.run(8, 2)
	assert_lt(target.health, health, "the wide one hit")
	assert_eq(system.shots.all(), [thin], "the thin one flew past")


## Beside Babylon 5 in Ran (star systems step 1: the zone's origin is the
## star), where Jolt's float rounding made rays miss.
const FAR := Vector3(158307547400.6, 0, -600)


func test_far_from_the_origin_a_slanting_shot_still_hits() -> void:
	# Jolt's broadphase tests rays in single precision (16 km between floats out
	# here): a ray 1 mm off axis-aligned missed the hull it passed through.
	var target := _starfury(FAR)
	await Ticks.run(1)
	var health := target.health
	system.shots.add(Shot.new(FAR + Vector3(-0.1, -300, 0), Vector3(1, 3000, 0), 1, 20.0))
	await Ticks.run(10, 2)
	assert_lt(target.health, health, "hit")


func test_far_from_the_origin_a_rewound_slanting_shot_still_hits() -> void:
	var target := _starfury(FAR)
	await Ticks.run(10, 1)
	Ticks.excuse_jolt_job_pool(get_errors())  # Known; zones/CLAUDE.md.
	var health := target.health
	var shot := Shot.new(FAR + Vector3(-0.1, -300, 0), Vector3(1, 3000, 0), 10, 20.0)
	shot.rewind_ticks = 5
	system.shots.add(shot)
	await Ticks.run(10, 11)
	Ticks.excuse_jolt_job_pool(get_errors())
	assert_lt(target.health, health, "hit")


func test_a_hull_is_its_body_and_the_bodies_under_it_but_not_its_crew() -> void:
	# The Hyperion's turret bases are static bodies of their own: a shot at one
	# hits the ship (HullProbe tests a ship alone, in its own frame).
	var hyperion: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(hyperion)
	var bodies := HullProbe.hull_bodies(hyperion)
	assert_eq(bodies[0], hyperion)
	assert_gt(bodies.size(), 1, "its turret bases")
	for body in bodies:
		assert_false(body is CharacterBody3D, "no crew")
	var base := bodies[1]
	var probe := HullProbe.new()
	var centre := hyperion.global_transform.affine_inverse() * base.global_position
	assert_lt(probe.fraction(hyperion, centre + Vector3(0, 200, 0), centre - Vector3(0, 200, 0), 0.0, 1), INF,
			"a line down through a turret base hits")


func test_of_two_ships_in_its_path_the_nearer_is_hit() -> void:
	# Each ship is tested alone, in its own frame (HullProbe); the fractions
	# along the same stretch decide which was first.
	var near := _starfury(Vector3(0, 0, -100))
	var far := _starfury(Vector3(0, 0, -130))
	await Ticks.run(1)
	var near_health := near.health
	var far_health := far.health
	system.shots.add(Shot.new(Vector3(0, 0, -60), Vector3(0, 0, -6000), 1, 20.0))  # 100 m a tick: both in one.
	await Ticks.run(3, 1)  # Fired in tick 1: its step tests the stretch to tick 2.
	assert_lt(near.health, near_health, "the nearer one")
	assert_eq(far.health, far_health, "not the one behind it")
