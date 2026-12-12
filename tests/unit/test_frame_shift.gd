extends GutTest
## FrameShift: a client draws a remote ship, sampled from snapshots at server
## tick `at`, relative to the body it moves with as that body is shown now
## (star systems 2c). Ran: Babylon 5 orbits Epsilon III at 2,257 m/s (37.6 m a
## tick) with a 300 km reference frame; Epsilon III is held still.

var ephemeris: Ephemeris


func before_each() -> void:
	ephemeris = Ephemeris.new(load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem)


func _b5(tick: float) -> Vector3:
	return ephemeris.position_of(&"babylon_5", System.seconds_at(tick))


## A point [param metres] from B5 at [param tick], away from Epsilon III.
func _beside_b5(metres: float, tick: float) -> Vector3:
	var planet := ephemeris.position_of(&"epsilon_iii", System.seconds_at(tick))
	return _b5(tick) + (_b5(tick) - planet).normalized() * metres


func test_a_ship_beside_babylon_5_is_drawn_beside_it_as_shown_now() -> void:
	# Drawn 15 ticks in the past while B5 is shown now: 690 m behind it, unshifted.
	var frame := FrameShift.new()
	var at := 1000.0
	var shown := 1015.0
	var ship := _beside_b5(500.0, at)
	var moved := ship + frame.shift(ephemeris, ship, at, shown, 1015)
	assert_eq(frame.body, &"babylon_5")
	assert_almost_eq(moved - _b5(shown), ship - _b5(at), Vector3.ONE * 1e-3, "the same offset from B5")
	assert_almost_eq((_b5(shown) - _b5(at)).length(), 15 * 46.1, 1.0)


func test_its_velocity_turns_with_the_body() -> void:
	var frame := FrameShift.new()
	frame.shift(ephemeris, _beside_b5(500.0, 1000.0), 1000.0, 1015.0, 1015)
	var expected := ephemeris.velocity_of(&"babylon_5", System.seconds_at(1015.0)) \
			- ephemeris.velocity_of(&"babylon_5", System.seconds_at(1000.0))
	assert_almost_eq(frame.velocity_shift(ephemeris, 1000.0, 1015.0), expected, Vector3.ONE * 1e-9)


func test_far_from_babylon_5_it_goes_with_epsilon_iii() -> void:
	var frame := FrameShift.new()
	var ship := _beside_b5(1000e3, 1000.0)
	var d := frame.shift(ephemeris, ship, 1000.0, 1015.0, 1015)
	assert_eq(frame.body, &"epsilon_iii")
	assert_almost_eq(d, Vector3.ZERO, Vector3.ONE * 1e-6, "Epsilon III is held still")


func test_leaving_babylon_5_it_stays_a_little_then_blends_over_a_second() -> void:
	# Two bodies' shifts differ by hundreds of metres: switched at once, the
	# ship would hop that far (owner 2026-12-06: blend over 1 s).
	var frame := FrameShift.new()
	frame.shift(ephemeris, _beside_b5(290e3, 1000.0), 1000.0, 1015.0, 1015)
	assert_eq(frame.body, &"babylon_5")
	var b5_shift := _b5(1015.0) - _b5(1000.0)
	var d := frame.shift(ephemeris, _beside_b5(320e3, 1000.0), 1000.0, 1015.0, 1016)
	assert_eq(frame.body, &"babylon_5", "just past its 300 km frame: still with it")
	assert_almost_eq(d, b5_shift, Vector3.ONE * 1e-3)
	d = frame.shift(ephemeris, _beside_b5(340e3, 1000.0), 1000.0, 1015.0, 1020)
	assert_eq(frame.body, &"epsilon_iii", "out past 330 km")
	assert_almost_eq(d, b5_shift, Vector3.ONE * 1e-3, "the blend starts where it was")
	d = frame.shift(ephemeris, _beside_b5(340e3, 1000.0), 1000.0, 1015.0, 1020 + FrameShift.BLEND_TICKS / 2)
	assert_almost_eq(d, b5_shift * 0.5, Vector3.ONE * 1e-3, "halfway after half a second")
	d = frame.shift(ephemeris, _beside_b5(340e3, 1000.0), 1000.0, 1015.0, 1020 + FrameShift.BLEND_TICKS)
	assert_almost_eq(d, Vector3.ZERO, Vector3.ONE * 1e-6, "then with Epsilon III alone")


func test_coming_in_it_takes_babylon_5_at_its_frame_and_blends_too() -> void:
	var frame := FrameShift.new()
	frame.shift(ephemeris, _beside_b5(400e3, 1000.0), 1000.0, 1015.0, 1015)
	assert_eq(frame.body, &"epsilon_iii")
	var d := frame.shift(ephemeris, _beside_b5(299e3, 1000.0), 1000.0, 1015.0, 1016)
	assert_eq(frame.body, &"babylon_5", "inside its frame at once")
	assert_almost_eq(d, Vector3.ZERO, Vector3.ONE * 1e-6, "blending from Epsilon III's")


func test_without_bodies_nothing_moves() -> void:
	var frame := FrameShift.new()
	assert_eq(frame.shift(null, Vector3(1, 2, 3), 10.0, 20.0, 20), Vector3.ZERO)


func test_a_shot_is_drawn_with_the_body_its_shooter_moves_with() -> void:
	# Its shooter is drawn relative to B5; drawn where it is, a bolt fired
	# beside B5 appeared hundreds of metres behind its gun.
	var origin := _beside_b5(200.0, 1000.0)
	var v := ephemeris.velocity_of(&"babylon_5", System.seconds_at(1000.0)) + Vector3(0, 0, -3000)
	var shot := Shot.new(origin, v, 1000, 20.0)
	var drawn := shot.drawn_position(1005.0, 1020.0, ephemeris)
	assert_eq(shot.frame_body, &"babylon_5")
	assert_almost_eq(drawn - _b5(1020.0), shot.position_at(1005.0) - _b5(1005.0), Vector3.ONE * 1e-3)
	assert_eq(shot.drawn_position(1005.0, 1020.0, null), shot.position_at(1005.0), "no bodies: where it is")


func test_a_remote_ship_is_drawn_beside_babylon_5_as_shown_now() -> void:
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.snapshots.drawing_forced = true  # As on a client.
	var v := ephemeris.velocity_of(&"babylon_5", System.seconds_at(1000.0))
	for tick in [1000, 1002]:
		var s := FlightIntegrator.FlightState.new()
		s.transform = Transform3D(Basis(), _beside_b5(500.0, 1000.0) + v * (tick - 1000) / 60.0)
		s.linear_velocity = v
		fighter.snapshots.buffer.push(tick, s)
	assert_true(fighter.snapshots.show(1001.0, 1016.0))
	assert_almost_eq(fighter.global_position - _b5(1016.0), _beside_b5(500.0, 1000.0) - _b5(1000.0),
			Vector3.ONE * 0.5, "beside B5 where this machine shows it, not 560 m behind")
	assert_true(fighter.snapshots.show(1001.0), "without a shown tick")
	assert_almost_eq(fighter.global_position - _b5(1001.0), _beside_b5(500.0, 1000.0) - _b5(1000.0),
			Vector3.ONE * 0.5, "where the snapshots have it")


func test_drawn_before_its_first_snapshot_it_keeps_that_snapshots_offset() -> void:
	# A new ship's first snapshot arrives stamped a few ticks after the moment
	# this machine draws other ships at; the buffer gives that snapshot for
	# the earlier moment. Shifted from the earlier moment, it was drawn that
	# many ticks of B5's motion off (188 m after a launch: frame run,
	# 2026-12-09); shifted from its own tick it keeps its offset from B5.
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.snapshots.drawing_forced = true  # As on a client.
	var s := FlightIntegrator.FlightState.new()
	s.transform = Transform3D(Basis(), _beside_b5(500.0, 1010.0))
	s.linear_velocity = ephemeris.velocity_of(&"babylon_5", System.seconds_at(1010.0))
	fighter.snapshots.buffer.push(1010, s)
	assert_true(fighter.snapshots.show(1005.0, 1020.0))
	assert_almost_eq(fighter.global_position - _b5(1020.0), _beside_b5(500.0, 1010.0) - _b5(1010.0),
			Vector3.ONE * 0.5, "beside B5 as in its snapshot, not 5 ticks of B5's motion off")


func test_a_second_change_mid_blend_carries_on_from_where_it_was() -> void:
	# Starting again from the middle body's whole shift, the ship hopped.
	var frame := FrameShift.new()
	frame.shift(ephemeris, _beside_b5(290e3, 1000.0), 1000.0, 1015.0, 1000)
	var leaving := frame.shift(ephemeris, _beside_b5(340e3, 1000.0), 1000.0, 1015.0, 1010)
	assert_eq(frame.body, &"epsilon_iii")
	var mid := frame.shift(ephemeris, _beside_b5(340e3, 1000.0), 1000.0, 1015.0, 1040)
	assert_almost_eq(mid, leaving * 0.5, Vector3.ONE * 1e-3, "halfway out")
	var back := frame.shift(ephemeris, _beside_b5(200e3, 1000.0), 1000.0, 1015.0, 1041)
	assert_eq(frame.body, &"babylon_5", "back inside")
	assert_almost_eq(back, mid, Vector3.ONE * 1e-3, "from where it was, not B5's whole shift")
	var later := frame.shift(ephemeris, _beside_b5(200e3, 1000.0), 1000.0, 1015.0, 1041 + FrameShift.BLEND_TICKS / 2)
	assert_almost_eq(later, mid.lerp(leaving, 0.5), Vector3.ONE * 1e-3, "then blends on to B5's")


func test_a_shot_takes_its_shooters_body() -> void:
	var system := Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	var shooter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(shooter)
	shooter.snapshots.frame.body = &"epsilon_iii_moon"  # However its drawing chose.
	var shot := Shot.new(_beside_b5(200.0, 1000.0), Vector3.ZERO, 1000, 20.0, shooter)
	shot.drawn_position(1005.0, 1020.0, ephemeris)
	assert_eq(shot.frame_body, &"epsilon_iii_moon")


func test_the_ephemeris_keeps_two_times() -> void:
	var a := ephemeris.position_of(&"babylon_5", 10.0)
	var b := ephemeris.position_of(&"babylon_5", 20.0)
	assert_eq(ephemeris.position_of(&"babylon_5", 10.0), a)
	assert_eq(ephemeris.position_of(&"babylon_5", 20.0), b)
	assert_ne(a, b)
	assert_eq(ephemeris._other_time, 10.0, "both kept")
