extends GutTest
## Babylon 5's cobra bays turn past its fixed upper frame, and ships launched into it
## (playtest, 2026-12-27). A launch is held until its way out is clear (owner).

const Ticks := preload("res://tests/unit/ticks.gd")
const TURN := 4800  # Ticks in one turn at 0.75 rpm.

var galaxy: Galaxy
var system: System
var ea: Faction
var b5: Ship
var _clock: int


func before_each() -> void:
	_clock = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5") as Ship
	b5.ship_id = galaxy.ids.next_ship()
	(b5.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	system.add_station(b5)
	b5.faction_id = ea.faction_id


func after_each() -> void:
	NetworkTime._tick = _clock


## The middle arm of cobra bay [param bay].
func _arm(bay: int, slot := 4) -> Node3D:
	return b5.get_node("rotation/Cobra_Bays/Spawner/Cobra Bay%d/spawn_arms/CobraBayArm%d" % [bay, slot])


## A Starfury given to [param arm] at tick [param tick].
func _given(arm: Node3D, tick: int) -> Ship:
	NetworkTime._tick = tick
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	arm.spawn_ship(fighter)
	return fighter


## Puts [param arm] back as if its launch were long over, [param fighter] gone.
func _clear(arm: Node3D, fighter: Ship) -> void:
	arm.ship = null
	arm.deploy_start_tick = -1
	arm.is_ready = true
	fighter.get_parent().remove_child(fighter)
	fighter.free()


## Metres from where [param arm] lets a ship go at tick [param tick] to the station's
## fixed hull, straight out; INF when nothing is there. Worked out apart from the arm's
## own check: the section turned by hand, and a ball the ship's size moved along.
func _hull_ahead(arm: Node3D, tick: float, radius: float) -> float:
	var section := b5.get_node("rotation") as RotatingSection
	section.rotation.z = RotatingSection.angle_at(0.0, section.rpm, tick, NetworkTime.ticktime)
	arm._pose("deploy", arm.deploy_ticks() * NetworkTime.ticktime)
	var from: Transform3D = arm._spawn_transform()
	var query := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = radius
	query.shape = ball
	query.transform = Transform3D(Basis(), from.origin)
	query.motion = -from.basis.z * 1000.0
	var turning: Array[RID] = []
	for body: PhysicsBody3D in section.find_children("*", "PhysicsBody3D", true, false):
		turning.append(body.get_rid())
	for ship in system.get_ships():
		if ship != b5:
			turning.append(ship.get_rid())
	query.exclude = turning
	var safe := system.find_world_3d().direct_space_state.cast_motion(query)[0]
	return INF if safe >= 1.0 else safe * 1000.0


## The first tick from [param from] on at which [param arm]'s usual launch, given its
## ship then, would (or wouldn't) fly into the hull.
func _tick_when(arm: Node3D, blocked: bool) -> int:
	for tick in range(0, TURN, 60):
		if is_finite(_hull_ahead(arm, tick + arm.WAIT_TICKS + arm.deploy_ticks(), 8.0)) == blocked:
			return tick
	return -1


func test_a_bay_under_the_frame_waits_for_a_clear_way() -> void:
	var arm := _arm(1)
	var tick := _tick_when(arm, true)
	assert_gt(tick, -1, "the frame does pass over it")
	var fighter := _given(arm, tick)
	assert_gt(arm.deploy_start_tick, tick + arm.WAIT_TICKS, "held")
	assert_almost_eq(arm.held_seconds, (arm.deploy_start_tick - tick - arm.WAIT_TICKS) / 60.0, 1e-3)
	assert_eq(_hull_ahead(arm, arm.deploy_start_tick + arm.deploy_ticks(), fighter.visual_radius()), INF)
	assert_true(fighter.freeze, "on its arm meanwhile")


func test_a_clear_bay_launches_as_soon_as_ever() -> void:
	var arm := _arm(1)
	var tick := _tick_when(arm, false)
	_given(arm, tick)
	assert_eq(arm.deploy_start_tick, tick + arm.WAIT_TICKS)
	assert_eq(arm.held_seconds, 0.0)


func test_no_bay_launches_into_the_hull_at_any_moment_of_a_turn() -> void:
	var longest := 0.0
	var slowest := 0
	var held := 0
	var launches := 0
	for bay in range(1, 5):
		var arm := _arm(bay, bay)  # Any of its arms: a different one in each.
		for tick in range(0, TURN, 120):
			var began := Time.get_ticks_usec()
			var fighter := _given(arm, tick)
			slowest = maxi(slowest, Time.get_ticks_usec() - began)
			longest = maxf(longest, arm.held_seconds)
			launches += 1
			held += int(arm.held_seconds > 0.0)
			var ahead := _hull_ahead(arm, arm.deploy_start_tick + arm.deploy_ticks(), fighter.visual_radius())
			if is_finite(ahead):
				fail_test("bay %d given a ship at %d: hull %.0f m ahead" % [bay, tick, ahead])
			_clear(arm, fighter)
	assert_gt(held, 0, "some were held")
	assert_lt(longest, 20.0, "none for long")
	gut.p("%d of %d held, longest %.1f s, slowest launch %.1f ms" % [held, launches, longest, slowest / 1000.0])


func test_a_ship_the_frame_would_have_hit_flies_out_unhurt() -> void:
	var arm := _arm(1)
	var tick := _tick_when(arm, true)
	var fighter := _given(arm, tick)
	var hull := fighter.health
	var ticks: int = arm.deploy_start_tick - tick + 600
	await Ticks.run(ticks, tick, 4)
	NetworkTime._tick = tick + ticks
	assert_false(fighter.freeze, "let go")
	assert_eq(fighter.health, hull)
	var speed := (fighter.linear_velocity - b5.motion_velocity()).length()
	assert_almost_eq(speed, arm.LAUNCH_SPEED, 4.0, "not stopped (B5's orbit curves away at 0.2 m/s²)")


func test_one_let_go_misses_a_neighbour_still_held() -> void:
	# Held launches go close together. The held ship was put a tick of B5's way (46 m)
	# ahead before each step: into the one just let go three arms along (41 m).
	var tick := _tick_when(_arm(1), false)
	var first := _given(_arm(1, 4), tick)
	await Ticks.run(15, tick, 4)
	var second := _given(_arm(1, 7), tick + 15)
	await Ticks.run(300, tick + 15, 4)
	NetworkTime._tick = tick + 315
	for fighter: Ship in [first, second]:
		var speed := (fighter.linear_velocity - b5.motion_velocity()).length()
		assert_almost_eq(speed, _arm(1).LAUNCH_SPEED, 1.0, "with B5, off its arm")


func _launch_player(tick: int) -> Ship:
	NetworkTime._tick = tick
	var data := Character.pilot_data("Ann", ea.faction_id, 1, galaxy.ids.next_pilot(), 7)
	var pilot: Character = b5.get_node("CrewMultiplayerSpawner").spawn(data)
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids), "")
	return system.get_ships().filter(func(s: Ship) -> bool: return s != b5)[0]


func test_a_held_pilot_is_told_why() -> void:
	var fighter := _launch_player(_tick_when(_arm(1, 1), true))
	assert_string_starts_with(fighter.comms.reply, "Launch held: the station's frame is in the way, ")
	assert_true(fighter.comms.reply.ends_with(" s"), fighter.comms.reply)
	await wait_seconds(2.5)
	assert_true(fighter.is_spawning, "still launching while it is held")


func test_a_pilot_not_held_is_told_nothing() -> void:
	var fighter := _launch_player(_tick_when(_arm(1, 1), false))
	assert_eq(fighter.comms.reply, "")
	await wait_seconds(2.5)
	assert_false(fighter.is_spawning)
