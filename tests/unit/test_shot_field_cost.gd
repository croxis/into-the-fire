extends GutTest
## A battle's shots (up to 770 with 12 Raiders attacking) checked against every ship held a
## Steam Deck hosting at under 1 frame a second (2026-12-27). ShotField lists the ships once a
## step and skips those too far off; it must hit exactly what a plain check of each ship would.

const SystemScene := preload("res://systems/system_template.tscn")
const FAR := Vector3(158307547400.6, 0, -600)  # Beside Babylon 5 in Ran.
const SHOTS := 300
const STEPS := 12


## Counts how often it is asked for its ships.
class CountedSystem extends System:
	var asked := 0

	func get_ships() -> Array[Ship]:
		asked += 1
		return super()


var system: System


func _make_system(counted := false) -> void:
	system = SystemScene.instantiate()
	if counted:
		system.set_script(CountedSystem)
	add_child_autofree(system)


func _ship(id: StringName, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(id)
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	ship.invulnerable = true  # Every shot meets the same ships, however many hit before it.
	return ship


func test_ships_are_listed_once_a_step_however_many_shots() -> void:
	_make_system(true)
	_ship(&"b5:aurora_starfury", Vector3.ZERO)
	for i in 20:
		system.shots.add(Shot.new(Vector3(5000 + i, 0, 0), Vector3(0, 0, -700), 0, 1.0))
	(system as CountedSystem).asked = 0
	system.shots.step(1)
	assert_eq((system as CountedSystem).asked, 1)


## The ship a shot hits by testing every ship there is, nearest first, with nothing skipped:
## [ship, where], or [] for none. Where each was [param back] ticks ago comes from the
## field's own record.
func _plain_hit(probe: HullProbe, shot: Shot, tick: int, ticks: int) -> Array:
	var field := system.shots
	var from := shot.position_at(maxi(shot.fire_tick, tick - ticks))
	var to := shot.position_at(tick)
	var best := INF
	var out := []
	for ship in system.get_ships():
		if ship == shot.shooter or from == to:
			continue
		var then := [ship.global_transform, ship.global_transform]
		if ticks > 1:
			then[0] = field._transform_at(ship, tick - ticks)
		if shot.rewind_ticks > 0:
			then = field._rewound_pair(ship, tick, shot.rewind_ticks)
		var a: Vector3 = then[0].affine_inverse() * from
		var b: Vector3 = then[1].affine_inverse() * to
		var fraction := probe.fraction(ship, a, b, shot.radius_at(tick), tick)
		if fraction < best:
			best = fraction
			out = [ship, ship.global_transform * a.lerp(b, fraction)]
	return out


## Flies ships and shots at them for STEPS steps of [param ticks] ticks and checks every hit.
func _check_hits(centre: Vector3, ticks: int, rewind: int) -> void:
	_make_system()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var ships: Array[Ship] = [_ship(&"b5:babylon_5", centre)]
	var speeds: Array[Vector3] = [Vector3.ZERO]
	for i in 8:
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
		ships.append(_ship(&"b5:raider_fighter" if i % 2 else &"b5:aurora_starfury", centre + Vector3(0, 6000, 0) + way * 700.0))
		speeds.append(Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 400.0)
	var field := system.shots
	var start := 100
	for past in range(20, 0, -1):  # A record to rewind to.
		_fly(ships, speeds, -past / 60.0)
		field.record_history(start - past, 1)
		_fly(ships, speeds, past / 60.0)
	field.record_history(start, ticks)
	for i in SHOTS:
		var n := rng.randi_range(0, ships.size() - 1)
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var back := rewind if i % 2 else 0
		var seen := ships[n].global_position - speeds[n] * back / 60.0  # Where its shooter saw it.
		var from := seen + way * (ships[n].visual_radius() + rng.randf_range(5.0, 500.0))
		var aim := seen + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 2.0
		var shot := Shot.new(from, (aim - from).normalized() * 765.0 + speeds[n], start, 1.0, ships[(n + 1) % ships.size()])
		shot.radius = [0.0, 0.5, 6.0][i % 3]
		shot.growth = 0.5
		shot.rewind_ticks = back
		field.add(shot)
	var hits := {}
	field.hit.connect(func(shot: Shot, target: Ship, at: Vector3) -> void: hits[shot] = [target, at])
	var probe := HullProbe.new()
	var total := 0
	for s in STEPS:
		var tick := start + (s + 1) * ticks
		_fly(ships, speeds, ticks / 60.0)
		field.record_history(tick, ticks)
		var expected := {}
		for shot in field.all():
			var hit := _plain_hit(probe, shot, tick, ticks)
			if hit:
				expected[shot] = hit
		hits.clear()
		field.step(tick, ticks)
		assert_eq(hits.size(), expected.size(), "hits at tick %d" % tick)
		for shot: Shot in expected:
			assert_eq(hits.get(shot, [null])[0], expected[shot][0], "who is hit at tick %d" % tick)
			if hits.has(shot):
				assert_eq(hits[shot][1], expected[shot][1], "where at tick %d" % tick)
		total += expected.size()
	assert_gt(total, SHOTS / 5, "enough hits to tell")


func _fly(ships: Array[Ship], speeds: Array[Vector3], seconds: float) -> void:
	for i in ships.size():
		ships[i].place(Transform3D(ships[i].global_basis, ships[i].global_position + speeds[i] * seconds))


func test_it_hits_what_a_plain_check_does() -> void:
	_check_hits(Vector3.ZERO, 1, 0)


func test_it_does_far_from_the_origin_with_joined_players_shots() -> void:
	_check_hits(FAR, 1, 15)


func test_it_does_in_a_slowed_system() -> void:
	_check_hits(FAR, 4, 0)


func test_it_does_in_a_slowed_system_with_joined_players_shots() -> void:
	_check_hits(FAR, 4, 14)
