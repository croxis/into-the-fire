extends GutTest
## NPC fire discipline: GunAim.line_clear says whether the first hull along a
## gun's line is the enemy's (or none), so a pilot or turret holds fire rather
## than shoot through a friend. Far from the zone origin too: beside Babylon 5
## in Ran, Jolt's single-precision broadphase let slanted rays miss hulls.

const Ticks := preload("res://tests/unit/ticks.gd")
const SystemScene := preload("res://systems/system_template.tscn")

## Beside Babylon 5 in Ran (the zone's origin is the star).
const FAR := Vector3(158307547400.6, 0, -600)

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
	ship.place(Transform3D(Basis(), at))
	return ship


## A shooter at [param origin], an enemy 600 m off on a slanted line, and
## (when [param friend_between]) a friendly fighter halfway along it.
func _line(origin: Vector3, friend_between: bool) -> Dictionary:
	var along := Vector3(1, 3, 0.001).normalized()  # Not axis-aligned.
	var shooter := _starfury(origin)
	var enemy := _starfury(origin + along * 600.0)
	if friend_between:
		_starfury(origin + along * 300.0)
	await Ticks.run(1)
	return {shooter = shooter, enemy = enemy, axis = along}


func test_near_the_origin_a_friend_in_the_way_blocks_the_line() -> void:
	var l: Dictionary = await _line(Vector3.ZERO, true)
	assert_false(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0), "a friend in the way")


func test_near_the_origin_a_clear_line_is_clear() -> void:
	var l: Dictionary = await _line(Vector3.ZERO, false)
	assert_true(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0))


func test_far_from_the_origin_a_friend_in_the_way_blocks_the_line() -> void:
	# A world ray out here, slanted, missed the friend it passed through.
	var l: Dictionary = await _line(FAR, true)
	assert_false(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0), "a friend in the way")


func test_far_from_the_origin_a_clear_line_is_clear() -> void:
	var l: Dictionary = await _line(FAR, false)
	assert_true(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0))


func test_far_from_the_origin_a_friend_beyond_the_enemy_does_not_block() -> void:
	var l: Dictionary = await _line(FAR, false)
	_starfury(FAR + l.axis * 900.0)
	await Ticks.run(1, 2)
	assert_true(GunAim.line_clear(l.shooter, l.enemy, l.axis, 1000.0), "the enemy is hit first")


func test_far_from_the_origin_a_turrets_line_is_from_its_guns() -> void:
	# A turret checks from its guns, not its ship's centre: from guns 40 m
	# aside, the same line passes beside the friend.
	var l: Dictionary = await _line(FAR, true)
	var aside: Vector3 = l.axis.cross(Vector3.FORWARD).normalized() * 40.0
	var guns: Vector3 = l.shooter.global_position + aside
	assert_false(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0), "from the centre: the friend")
	assert_true(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0, guns), "from the guns: clear")


func test_two_friends_on_the_line_the_nearer_one_blocks_each_tick() -> void:
	# The probe holds one hull at a time: asking about two in turn reloads it.
	var l: Dictionary = await _line(FAR, true)
	_starfury(FAR + l.axis * 450.0)
	await Ticks.run(1, 2)
	for i in 3:
		assert_false(GunAim.line_clear(l.shooter, l.enemy, l.axis, 700.0), "tick %d" % i)
		assert_true(GunAim.line_clear(l.shooter, l.enemy, l.axis, 250.0), "short of both")
		await Ticks.run(1, 3 + i)


# Every working gun's own line (GunAim.guns_clear) -----------------------------

## Starfury guns sit 1 to 2 m off its centre: a friend up here is in the way of the
## upper two (Gun3, Gun4) only. Found from its hull, which the test must not guess.
func _friend_over_the_centre_line(origin: Vector3) -> Dictionary:
	var shooter := _starfury(origin)
	var enemy := _starfury(origin + Vector3(0, 0, -600))
	var friend := _starfury(origin + Vector3(0, 0, -40))
	await Ticks.run(1)
	var up := 0.0
	while up < 20.0:
		friend.place(Transform3D(Basis(), origin + Vector3(0, up, -40)))
		await Ticks.run(1)
		if GunAim.line_clear(shooter, enemy, Vector3.FORWARD, 600.0) \
				and not GunAim.line_clear(shooter, enemy, Vector3.FORWARD, 600.0, _gun(shooter, "Gun3").global_position):
			return {shooter = shooter, enemy = enemy}
		up += 0.1
	fail_test("no place where only the upper guns are blocked")
	return {}


func _gun(ship: Ship, called: String) -> Gun:
	return ship.guns.get_node(called) as Gun


func test_a_friend_before_one_gun_only_blocks() -> void:
	for origin: Vector3 in [Vector3.ZERO, FAR]:
		var l: Dictionary = await _friend_over_the_centre_line(origin)
		if l.is_empty():
			return
		assert_false(GunAim.guns_clear(l.shooter, l.enemy, 600.0), "a friend before the upper guns, at %s" % origin)


func test_a_destroyed_gun_is_not_asked() -> void:
	var l: Dictionary = await _friend_over_the_centre_line(Vector3.ZERO)
	if l.is_empty():
		return
	for upper: String in ["Gun3", "Gun4"]:
		SystemHealth.of(_gun(l.shooter, upper)).points = 0.0
	assert_true(GunAim.guns_clear(l.shooter, l.enemy, 600.0), "only the lower guns fire")


func test_guns_with_nobody_in_the_way_are_clear() -> void:
	var shooter := _starfury(Vector3.ZERO)
	var enemy := _starfury(Vector3(0, 0, -600))
	_starfury(Vector3(60, 0, -300))
	await Ticks.run(1)
	assert_true(GunAim.guns_clear(shooter, enemy, 600.0))
