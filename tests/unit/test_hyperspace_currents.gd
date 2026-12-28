extends GutTest
## Hyperspace's currents (slice 2 step 4, owner 2026-12-13): the medium moves,
## and carries ships with it, so a pilot has to keep correcting to stay on a
## beam. A pure function of place, time and the world's seed
## (HyperspaceCurrents), so a client's prediction works out the same push as the
## server. Calm in a beacon's halo; the speed limit is measured relative
## to the current.

const DT := 1.0 / 60.0
const FAR := Vector3(400000, 50000, -300000)  # No beacon near.
const LIMIT := 1500.0

var galaxy: Galaxy
var normal: System
var hyperspace: System


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	normal = load("res://systems/system_template.tscn").instantiate()
	normal.name = "Normal"
	galaxy.zones.add_system(normal)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)


func _ship(zone: System, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	ship.linear_velocity = velocity
	ship.flight = FlightIntegrator.from_body(PhysicsServer3D.body_get_direct_state(ship.get_rid()))
	return ship


func _beacon(at: Vector3) -> SpaceObject:
	var beacon := Content.instantiate(NavBeacons.SCENE_ID) as SpaceObject
	hyperspace.add_object(beacon)
	beacon.place(Transform3D(Basis(), at))
	return beacon


## Flies a state as Ship._fly and Jolt do, for [param ticks] from tick 0.
func _fly(ship: Ship, s: FlightIntegrator.FlightState, ticks: int, thrust := Vector3.ZERO) -> void:
	for tick in ticks:
		var force := thrust + ship.forces.total(s, thrust, tick)
		s.linear_velocity += force * ship.flight.inverse_mass * DT
		s.transform.origin += s.linear_velocity * DT


func _state(at: Vector3, velocity: Vector3) -> FlightIntegrator.FlightState:
	var s := FlightIntegrator.FlightState.new()
	s.transform = Transform3D(Basis(), at)
	s.linear_velocity = velocity
	return s


# --- The current ---------------------------------------------------------------

func test_the_same_seed_gives_the_same_currents_everywhere() -> void:
	var a := HyperspaceCurrents.new(7, 60.0)
	var b := HyperspaceCurrents.new(7, 60.0)
	assert_eq(a.at(FAR, 100.0), b.at(FAR, 100.0))
	assert_ne(a.at(FAR, 100.0), HyperspaceCurrents.new(8, 60.0).at(FAR, 100.0))


func test_they_run_at_about_60_m_s() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var sum := 0.0
	var most := 0.0
	for i in 4000:
		var c := HyperspaceCurrents.new(i % 20, 60.0).at(Vector3(rng.randf_range(-1e6, 1e6),
				rng.randf_range(-1e6, 1e6), rng.randf_range(-1e6, 1e6)), rng.randf_range(0.0, 1e5))
		sum += c.length_squared()
		most = maxf(most, c.length())
	assert_almost_eq(sqrt(sum / 4000.0), 60.0, 4.0, "rms")
	assert_lt(most, 240.1, "never more than its waves add up to")


func test_they_change_over_tens_of_km_and_slowly_with_time() -> void:
	var currents := HyperspaceCurrents.new(3, 60.0)
	var here := currents.at(FAR, 0.0)
	assert_lt(here.distance_to(currents.at(FAR + Vector3(1000, 0, 0), 0.0)), 15.0, "1 km on: much the same")
	assert_lt(here.distance_to(currents.at(FAR, 10.0)), 15.0, "10 s later too")
	var far_apart := 0.0
	for km in [30, 60, 90]:
		far_apart = maxf(far_apart, here.distance_to(currents.at(FAR + Vector3(km * 1000, 0, 0), 0.0)))
	assert_gt(far_apart, 30.0, "but not tens of km on")
	assert_gt(here.distance_to(currents.at(FAR, 400.0)), 10.0, "nor minutes later")


func test_only_hyperspace_has_them() -> void:
	assert_eq(normal.current_at(FAR, 5.0), Vector3.ZERO)
	assert_ne(hyperspace.current_at(FAR, 5.0), Vector3.ZERO)


func test_it_is_calm_by_a_beacon() -> void:
	var open := hyperspace.current_at(FAR, 5.0)
	var beacon := _beacon(FAR + Vector3(0, 29900, 0))
	assert_eq(hyperspace.current_at(FAR, 5.0), Vector3.ZERO, "in its halo")
	beacon.place(Transform3D(Basis(), FAR + Vector3(0, 35000, 0)))
	var half := hyperspace.current_at(FAR, 5.0)
	assert_almost_eq(half, open * 0.5, Vector3.ONE * 1e-6, "fading in")
	beacon.place(Transform3D(Basis(), FAR + Vector3(0, 40100, 0)))
	assert_eq(hyperspace.current_at(FAR, 5.0), open)


func test_no_current_anywhere_in_a_halo() -> void:
	assert_gte(HyperspaceCurrents.CALM_WITHIN, _beacon(FAR).tachyon_halo_m, "owner, 2026-12-28")


func test_a_client_goes_by_a_beacon_it_no_longer_has() -> void:
	# Out of the halo off the beam its client loses the beacon, while the current there is still
	# partly calmed: without it, every tick of the way out would be a wrong prediction.
	var beacon := _beacon(FAR + Vector3(0, 35000, 0))
	beacon.ship_id = 77
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	var client := SceneMultiplayer.new()
	client.multiplayer_peer = peer
	get_tree().set_multiplayer(client, hyperspace.get_path())
	var server_has := hyperspace.current_at(FAR, 5.0)
	beacon.get_component(BeaconRoute).remove_from_group(BeaconRoute.GROUP)  # As despawned.
	assert_almost_eq(hyperspace.current_at(FAR, 5.0), server_has, Vector3.ONE * 1e-9)
	assert_true(hyperspace.in_halo(FAR + Vector3(0, 6000, 0)))
	get_tree().set_multiplayer(null, hyperspace.get_path())
	peer.close()
	assert_ne(hyperspace.current_at(FAR, 5.0), server_has, "the server has only what is there")


# --- Ships in it ---------------------------------------------------------------

func test_a_coasting_ship_is_carried_as_the_current_changes() -> void:
	var ship := _ship(hyperspace, FAR)
	var s := _state(FAR, Vector3(0, 0, -1500))
	var through := s.linear_velocity - hyperspace.current_at(FAR, 0.0)
	_fly(ship, s, 3600)  # A minute: 90 km.
	var now := s.linear_velocity - hyperspace.current_at(s.transform.origin, 3600 * DT)
	assert_almost_eq(now, through, Vector3.ONE * 0.1, "its motion through the medium stays")
	assert_gt(Vector2(s.transform.origin.x - FAR.x, s.transform.origin.y - FAR.y).length(), 300.0,
			"so it is off its line")


func test_the_speed_limit_is_relative_to_the_current() -> void:
	var ship := _ship(hyperspace, FAR)
	var s := _state(FAR, Vector3(0, 0, -1990))
	_fly(ship, s, 600, Vector3(0, 0, -1) * 40.0 / ship.flight.inverse_mass)
	var through := s.linear_velocity - hyperspace.current_at(s.transform.origin, 600 * DT)
	assert_almost_eq(through.length(), LIMIT, 0.01)


func test_a_ship_in_normal_space_is_not_carried() -> void:
	var ship := _ship(normal, FAR)
	assert_eq(ship.forces.total(_state(FAR, Vector3(0, 0, -100)), Vector3.ZERO, 5), Vector3.ZERO)


func test_a_replay_is_carried_as_the_server_was() -> void:
	var ship := _ship(hyperspace, FAR, Vector3(30, 0, -1900))
	var start := _state(FAR, ship.linear_velocity)
	var prediction := ShipPrediction.new()
	for tick in range(1, 41):
		ship._helms()[0].throttle = Vector3(0.5, 0, -1)
		prediction.record(tick, ship._helms().map(func(h: HelmCapability) -> Dictionary: return h.input_record()))
		ship._rollback_tick(DT, tick, true)
		ship.place(Transform3D(ship.global_basis, ship.global_position + ship.linear_velocity * DT))
	var replayed := prediction.reconcile(start, 0, 40, ship.flight, DT, ship.replay_thrust, ship.forces.total)
	assert_almost_eq(replayed.linear_velocity, ship.linear_velocity, Vector3.ONE * 1e-3)
	assert_almost_eq(replayed.transform.origin, ship.global_position, Vector3.ONE * 1e-2)


# --- The seed ------------------------------------------------------------------

func test_a_client_gets_the_worlds_seed() -> void:
	var client: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(client)
	var zone: System = Content.instantiate(Zones.HYPERSPACE)
	client.zones.add_system(zone)
	var before := zone.current_at(FAR, 5.0)
	client.replicator.apply_snapshot(WorldReplicator.snapshot_of(galaxy.factions, galaxy.zones, galaxy.state.world_seed))
	assert_eq(client.state.world_seed, 1234)
	assert_eq(zone.current_at(FAR, 5.0), hyperspace.current_at(FAR, 5.0))
	assert_ne(zone.current_at(FAR, 5.0), before, "its zone was there before the seed came")


func test_each_new_world_gets_a_seed() -> void:
	var seeds := {}
	for i in 3:
		var world: Galaxy = load("res://Galaxy.tscn").instantiate()
		add_child_autofree(world)
		world.scenario_id = &"b5:testbox"
		world.start_new_world()
		seeds[world.state.world_seed] = true
	assert_eq(seeds.size(), 3)
	assert_does_not_have(seeds, 0)


func test_a_world_built_again_keeps_its_seed() -> void:
	# A client that joins while a lost game restarts is sent the world once, as
	# it joins: a new seed after that would leave its prediction wrong for good.
	var world: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	world.state.world_seed = 1234  # As the world before left it.
	world.scenario_id = &"b5:testbox"
	world.start_new_world()
	assert_eq(world.state.world_seed, 1234)


# --- The look ------------------------------------------------------------------

func test_the_near_clouds_move_with_it() -> void:
	var clouds := NearClouds.new()
	clouds.drift_velocity = Vector3.ZERO
	hyperspace.add_child(clouds)
	clouds.carry(FAR, 2.0, 0.0)
	assert_almost_eq(clouds.drift, hyperspace.current_at(FAR, 0.0) * 2.0, Vector3.ONE * 1e-6)
