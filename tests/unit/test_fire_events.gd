extends GutTest
## Weapons netcode, slice W3: the server tells clients that know a ship when
## its guns fire (a fire event); each client flies the shot itself. The
## shooter's own client has already fired it (predicted), on its own timeline.

const SystemScene := preload("res://systems/system_template.tscn")

var system: System
var _peer: ENetMultiplayerPeer


func before_each() -> void:
	system = SystemScene.instantiate()
	add_child_autofree(system)


func after_each() -> void:
	if _peer:
		get_tree().set_multiplayer(null, system.get_path())
		_peer.close()
		_peer = null


func _starfury() -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	return ship


func _as_client() -> void:
	var client := SceneMultiplayer.new()
	_peer = ENetMultiplayerPeer.new()
	_peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = _peer
	get_tree().set_multiplayer(client, system.get_path())


func test_a_fire_event_survives_the_wire() -> void:
	var shot := Shot.new(Vector3(-80000.125, 3.5, 1.0e9), Vector3(10, -2000.5, 3), 4321, 20.0)
	var back: Dictionary = ShotField.decode_fire(ShotField.encode_fire(2, shot))
	assert_eq(back.gun, 2)
	assert_eq(back.tick, 4321)
	assert_eq(back.origin, shot.origin, "positions stay doubles")
	assert_almost_eq(back.velocity, shot.velocity, Vector3.ONE * 0.001)


func test_anything_else_is_not_a_fire_event() -> void:
	assert_null(ShotField.decode_fire("pew"))
	assert_null(ShotField.decode_fire(PackedByteArray([1, 2, 3])))
	var bytes := ShotField.encode_fire(0, Shot.new(Vector3.ZERO, Vector3.ZERO, 1, 1.0))
	bytes.encode_double(5, INF)
	assert_null(ShotField.decode_fire(bytes), "not finite")


func test_a_client_flies_a_shot_it_is_told_about() -> void:
	var ship := _starfury()
	_as_client()
	var shot := Shot.new(Vector3(5, 0, 0), Vector3(0, 0, -900), 77, 20.0)
	ship.guns._shot_fired(ShotField.encode_fire(1, shot))
	assert_eq(system.shots.count(), 1)
	var told: Shot = system.shots.all()[0]
	assert_eq(told.fire_tick, 77)
	assert_eq(told.shooter, ship)
	assert_false(told.predicted, "drawn with the ship that fired it, in the past")
	assert_eq(told.damage, (ship.get_node("Guns").get_child(1) as Gun).damage)


func test_a_fire_event_for_a_gun_that_does_not_exist_is_ignored() -> void:
	var ship := _starfury()
	_as_client()
	ship.guns._shot_fired(ShotField.encode_fire(200, Shot.new(Vector3.ZERO, Vector3.ZERO, 1, 1.0)))
	assert_eq(system.shots.count(), 0)


func test_the_shooters_client_fires_its_own_shot_at_once() -> void:
	var ship := _starfury()
	ship.prediction_forced = true  # Our player flies it.
	(ship.get_node("Guns").get_child(0) as Gun).fire_at(10)
	assert_eq(system.shots.count(), 1)
	assert_true(system.shots.all()[0].predicted, "drawn on this client's own timeline, with its ship")


func test_a_client_does_not_fire_guns_it_only_watches() -> void:
	var ship := _starfury()
	_as_client()
	(ship.get_node("Guns").get_child(0) as Gun).fire_at(10)  # An NPC's synced trigger, say.
	assert_eq(system.shots.count(), 0, "the server's fire event brings that shot")


## Our own shots are drawn on the tick our ship is drawn at: it moves only when
## its zone is stepped, a tick at a time (no physics interpolation), so a bolt
## drawn a fraction of a tick on (tick_factor) was ahead of it by the ship's
## speed times that fraction, a different amount each frame: the player's own
## bolts jittered and, drifting, sat off the aim line (owner, 2026-12-14).
func test_a_predicted_shot_is_drawn_at_this_machines_tick() -> void:
	var predicted := Shot.new(Vector3.ZERO, Vector3.ZERO, 1, 1.0)
	predicted.predicted = true
	var bolt := Bolt.new()
	add_child_autofree(bolt)
	bolt.shot = predicted
	for frame in 5:  # Over frames, wherever between ticks they fall.
		assert_eq(bolt.drawn_tick(), float(NetworkTime.tick))
		await get_tree().process_frame


## The same on a listen host, where the player's ship isn't predicted but is
## drawn at its last step too, as every ship there is.
func test_on_the_server_a_shot_is_drawn_at_the_tick() -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.ZERO, 1, 1.0)
	var bolt := Bolt.new()
	add_child_autofree(bolt)
	bolt.shot = shot
	for frame in 5:
		assert_eq(bolt.drawn_tick(), float(NetworkTime.tick))
		await get_tree().process_frame


func test_a_told_shot_has_its_guns_bolt_size() -> void:
	var ship := _starfury()
	_as_client()
	var gun := ship.get_node("Guns").get_child(1) as Gun
	ship.guns._shot_fired(ShotField.encode_fire(1, Shot.new(Vector3.ZERO, Vector3(0, 0, -900), 5, 1.0)))
	var told: Shot = system.shots.all()[0]
	assert_eq(told.radius, gun.bolt_radius)
	assert_eq(told.growth, gun.growth)


func _bolt_for(gun_index: int, fire_tick: int) -> Bolt:
	var ship := _starfury()
	var gun := ship.get_node("Guns").get_child(gun_index) as Gun
	var shot := gun.shot_from(Vector3.ZERO, Vector3(0, 0, 900), fire_tick)
	shot.gun_index = gun_index
	shot.predicted = true  # Drawn at this machine's tick, which the test controls.
	var bolt := Bolt.new()
	bolt.shot = shot
	add_child_autofree(bolt)
	return bolt


func _sound_of(bolt: Bolt) -> AudioStreamPlayer3D:
	var gun := bolt.shot.shooter.get_node("Guns").get_child(bolt.shot.gun_index)
	return gun.get_node("AudioStreamPlayer3D") as AudioStreamPlayer3D


func test_a_bolt_sounds_its_gun_when_it_is_first_drawn() -> void:
	var bolt := _bolt_for(2, NetworkTime.tick - 1)
	bolt._process(0.0)
	assert_true(_sound_of(bolt).playing, "the gun that fired it")
	assert_false((bolt.shot.shooter.get_node("Guns/Gun").get_node("AudioStreamPlayer3D") as AudioStreamPlayer3D).playing)


func test_a_bolt_is_not_heard_before_it_is_seen() -> void:
	# Another ship's shot arrives (fire event) before this machine draws the
	# moment it was fired: its sound waits for the bolt.
	var bolt := _bolt_for(1, NetworkTime.tick + 10)
	bolt._process(0.0)
	assert_false(_sound_of(bolt).playing)


func test_a_bolt_sounds_once() -> void:
	var bolt := _bolt_for(0, NetworkTime.tick - 1)
	bolt._process(0.0)
	_sound_of(bolt).stop()
	bolt._process(0.0)
	assert_false(_sound_of(bolt).playing)


func test_guns_overlap_their_own_sounds() -> void:
	# A Starfury gun fires every 0.25 s; its sound lasts about a second.
	var gun := _starfury().get_node("Guns").get_child(0) as Gun
	var player := gun.get_node("AudioStreamPlayer3D") as AudioStreamPlayer3D
	assert_gte(player.max_polyphony * gun.cooldown, player.stream.get_length(), "no shot cuts off the last one's sound")


func test_a_bolt_is_drawn_where_its_shot_is_along_its_flight() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var at := NetworkTime.tick
	var wide := CapsuleMesh.new()
	wide.radius = 0.25
	for i in 60:
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
		if i < 3:
			way = [Vector3.UP, Vector3.DOWN, Vector3.ZERO][i]
		var shot := Shot.new(way * 1000.0, way * 700.0, at - rng.randi_range(-2, 500), 1.0)
		shot.radius = [0.0, 0.5][i % 2]
		shot.growth = 0.3
		shot.predicted = i % 3 == 0
		var bolt := Bolt.new()
		var mesh := MeshInstance3D.new()
		mesh.name = "MeshInstance3D"
		mesh.mesh = wide
		bolt.add_child(mesh)
		bolt.shot = shot
		add_child_autofree(bolt)
		for frame in 2:  # What it keeps from the first frame must still be right.
			bolt._process(0.01)
			var along := way.normalized() if way else Vector3.FORWARD
			var up := Vector3.UP if absf(along.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
			var size := shot.radius_at(at) / 0.25 if shot.radius > 0.0 else shot.size_at(at)
			var want := Transform3D(Basis.looking_at(along, up).scaled(Vector3.ONE * size), shot.position_at(at))
			assert_true(bolt.global_transform.is_equal_approx(want), "shot %d, frame %d" % [i, frame])
