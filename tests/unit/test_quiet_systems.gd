extends GutTest
## A system without a player takes one long step every few ticks (ZoneStepper.quiet_ticks),
## and what is in it ends up where it would have at the full rate. One with a player in it
## runs every tick.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")
const EntryRideScript := preload("res://ship_systems/jump_point/entry_ride.gd")
const QUIET := 4

var galaxy: Galaxy
var system: System
var ea: Faction
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = Build.galaxy(self)
	galaxy.zone_stepper.quiet_ticks = QUIET
	system = Build.system(galaxy, "Here")
	ea = galaxy.factions.create("Earth Alliance")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


## Babylon 5's own system, with the station on its rails.
func _babylon_5() -> Ship:
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	(b5.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	return b5


# When ------------------------------------------------------------------------

func test_a_system_without_a_player_steps_every_few_ticks() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	fury.linear_velocity = Vector3(60, 0, 0)
	await Ticks.run(1, 100)
	assert_eq(system.step_ticks, QUIET)
	assert_almost_eq(fury.global_position.x, 4.0, 1e-3, "four ticks at 1 m a tick, in one step")
	await Ticks.run(3, 101)
	assert_almost_eq(fury.global_position.x, 4.0, 1e-3, "the ticks it has already covered")
	await Ticks.run(4, 104)
	assert_almost_eq(fury.global_position.x, 8.0, 1e-3)


func test_a_system_with_a_player_runs_every_tick() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	Build.player(galaxy, fury, "Ivanova")
	fury.linear_velocity = Vector3(60, 0, 0)
	await Ticks.run(1, 100)
	assert_eq(system.step_ticks, 1)
	assert_almost_eq(fury.global_position.x, 1.0, 1e-3)


func test_only_the_players_own_system_runs_every_tick() -> void:
	var elsewhere := Build.system(galaxy, "There")
	Build.player(galaxy, Build.starfury(galaxy, system, ea), "Ivanova")
	await Ticks.run(1, 100)
	assert_eq([system.step_ticks, elsewhere.step_ticks], [1, QUIET])


func test_a_player_who_is_away_does_not_count() -> void:
	var player := Build.player(galaxy, Build.starfury(galaxy, system, ea), "Ivanova")
	player.pilot_disconnected()
	await Ticks.run(1, 100)
	assert_eq(system.step_ticks, QUIET)
	player.player_connected = true
	await Ticks.run(4, 101)
	assert_eq(system.step_ticks, 1, "back within a step")


func test_the_system_the_host_is_looking_at_runs_every_tick() -> void:
	galaxy.zone_view.zone = system
	await Ticks.run(1, 100)
	assert_eq(system.step_ticks, 1, "before they have a character")
	galaxy.zone_view.zone = null


func test_every_system_is_ready_for_a_player_riding_into_a_vortex() -> void:
	# Where they come out must not be partway through a long step.
	var beyond := Build.system(galaxy, "Beyond")
	var fury := Build.starfury(galaxy, system, ea)
	Build.player(galaxy, fury, "Ivanova")
	await Ticks.run(1, 100)
	assert_eq(beyond.step_ticks, QUIET)
	fury.rides.entry = EntryRideScript.new()
	galaxy.zone_stepper.choose_rates(104)
	assert_eq(beyond.step_ticks, 1)
	fury.rides.entry = null


func test_nothing_is_slowed_unless_asked() -> void:
	galaxy.zone_stepper.quiet_ticks = 1
	var fury := Build.starfury(galaxy, system, ea)
	fury.linear_velocity = Vector3(60, 0, 0)
	await Ticks.run(1, 100)
	assert_almost_eq(fury.global_position.x, 1.0, 1e-3)


func test_the_rate_changes_only_between_steps() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	fury.linear_velocity = Vector3(60, 0, 0)
	await Ticks.run(2, 100)
	Build.player(galaxy, fury, "Ivanova")
	await Ticks.run(2, 102)
	assert_almost_eq(fury.global_position.x, 4.0, 1e-3, "no tick is flown twice")
	await Ticks.run(3, 104)
	assert_almost_eq(fury.global_position.x, 7.0, 1e-3, "nor left out")


# The same as at the full rate ---------------------------------------------------

func test_a_ship_beside_a_station_stays_beside_it() -> void:
	var b5 := _babylon_5()
	var fury := Build.starfury(galaxy, system, ea, b5.global_position + Vector3(0, 9000, 0))
	fury.linear_velocity = b5.motion_velocity()
	await Ticks.run(240, 0, 8)
	assert_almost_eq(fury.global_position - b5.global_position, Vector3(0, 9000, 0), Vector3.ONE * 2.0,
			"after 4 s, in which the station moved 9 km")


func test_a_station_is_where_its_body_is_when_the_step_ends() -> void:
	var b5 := _babylon_5()
	await Ticks.run(1, 100)
	var there := system.ephemeris.position_of(&"babylon_5", System.seconds_at(104))
	assert_almost_eq(b5.global_position, there, Vector3.ONE * 0.01)


func test_the_speed_limit_holds() -> void:
	system.speed_limit = 100.0
	var fury := Build.starfury(galaxy, system, ea)
	fury.linear_velocity = Vector3(0, 0, -400)
	await Ticks.run(8, 0)
	assert_almost_eq(fury.linear_velocity.length(), 100.0, 0.5)


func test_a_ship_riding_out_of_a_vortex_ends_where_it_would() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var ride := VortexRide.out_of(Transform3D(), Vector2(150, -80), 9500.0, 300.0, 1, 30, 10_000.0)
	fury.ride_data = ride.to_data()
	await Ticks.run(16, 0)
	assert_almost_eq(fury.global_position, ride.transform_at(16).origin, Vector3.ONE * 0.01, "on the path")
	await Ticks.run(24, 16)
	assert_true(fury.ride_data.is_empty(), "over at tick 31, partway through a step")
	var out := ride.transform_at(31).origin + ride.exit_velocity() * 9 * Ticks.DT
	assert_almost_eq(fury.global_position, out, Vector3.ONE * 0.5, "and flown on since")


func test_a_shot_hits_a_ship_that_moves_as_fast_as_a_station() -> void:
	# 2.3 km/s across the shot's way: where the ship is at each end of the step matters.
	var target := Build.ship(galaxy, system, &"b5:raider_fighter", ea, Vector3(0, 0, -400))
	var shooter := Build.starfury(galaxy, system, null, Vector3.ZERO)
	var gun: Gun = shooter.guns.list()[0]
	target.linear_velocity = Vector3(2300, 0, 0)
	var health := target.health
	await Ticks.run(4, 96)
	target.place(Transform3D(Basis(), Vector3(0, 0, -400)))
	system.shots.record_history(100)
	system.shots.add(gun.shot_from(Vector3.ZERO, Vector3(2300, 0, -1000), 100))
	await Ticks.run(40, 100)
	assert_true(not is_instance_valid(target) or target.health < health, "hit")


func test_what_happens_every_so_many_ticks_still_does() -> void:
	# Bays are looked at every 15 ticks, and 15 is no multiple of 4.
	var checks := 0
	for tick in 60:
		if tick % QUIET == 0 and System.falls_due(tick, DockingPolicy.CHECK_TICKS, QUIET):
			checks += 1
	assert_eq(checks, 4)
	for tick in 60:
		assert_eq(System.falls_due(tick, 15, 1), tick % 15 == 0, "at the full rate, as before")


# Between steps -----------------------------------------------------------------

func test_a_save_between_steps_keeps_ships_beside_their_station() -> void:
	NetworkTime._tick = 100
	var b5 := _babylon_5()
	var fury := Build.starfury(galaxy, system, ea, b5.global_position + Vector3(0, 9000, 0))
	fury.linear_velocity = b5.motion_velocity()
	await Ticks.run(1, 100)
	# The step has taken them to tick 104; a save at 101 puts the station where it is then.
	NetworkTime._tick = 101
	assert_eq(system.ticks_ahead(), 3)
	var saved := fury.to_record().motion.position
	var station := system.ephemeris.position_of(&"babylon_5", System.seconds_at(101))
	assert_almost_eq(saved - station, Vector3(0, 9000, 0), Vector3.ONE * 1.0)
	assert_gt((fury.global_position - station).distance_to(Vector3(0, 9000, 0)), 100.0, "its place alone is not")


func test_cargo_dumped_between_steps_stays_where_it_was_dumped() -> void:
	var b5 := _babylon_5()
	await Ticks.run(1, 100)
	NetworkTime._tick = 101
	var pod: SpaceObject = Content.instantiate(&"b5:cargo_container")
	pod.position = b5.global_position + Vector3(0, 9000, 0)
	DumpedCargo.hold_beside_body(pod, system)
	system.add_object(pod)
	assert_almost_eq(pod.global_position - b5.global_position, Vector3(0, 9000, 0), Vector3.ONE * 0.1)
	await Ticks.run(7, 101)
	assert_almost_eq(pod.global_position - b5.global_position, Vector3(0, 9000, 0), Vector3.ONE * 0.1)


# At the change of rate, and other pilots ------------------------------------------

func test_a_craft_flown_for_an_absent_player_is_steered_once_a_step() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var player := Build.player(galaxy, fury, "Ivanova")
	player.pilot_disconnected()
	player.set_ai_flies(true)
	player.ai_pilot.fly_to(Vector3(0, 0, -50_000))
	await Ticks.run(1, 100)
	var helm := ShipLaunch.helm_console(fury).get_capability(HelmCapability) as HelmCapability
	helm.throttle = Vector3(0.123, 0, 0)
	await Ticks.run(1, 101)
	assert_eq(helm.throttle, Vector3(0.123, 0, 0), "not between steps")
	await Ticks.run(3, 102)
	assert_ne(helm.throttle, Vector3(0.123, 0, 0))


func test_a_mouth_crossed_as_the_rate_changes_is_seen() -> void:
	# The gate's rails carry the mouth 37.6 m a tick: where the ship was is told by when it was.
	var fury := Build.starfury(galaxy, system, ea)
	await Ticks.run(1, 100)
	assert_eq(fury.rides._entry_check_tick, 100)
	Build.player(galaxy, fury, "Ivanova")
	await Ticks.run(4, 101)
	assert_eq(fury.rides._entry_check_tick, 104, "checked at 100, then four ticks later")
	assert_eq(fury.step_ticks, 1)


func test_an_absent_players_fighter_comes_to_rest() -> void:
	await _left_to_itself(&"b5:aurora_starfury")


func test_an_absent_players_shuttle_comes_to_rest() -> void:
	await _left_to_itself(&"b5:ea_shuttle_cargo")


## Flight assist brakes it, with a gain made for short steps.
func _left_to_itself(id: StringName) -> void:
	var craft := Build.ship(galaxy, system, id, ea)
	var player := Build.player(galaxy, craft, "Ivanova")
	craft.linear_velocity = Vector3(3, 2, 5)
	craft.angular_velocity = Vector3(0.1, 0.2, 0.05)
	player.pilot_disconnected()
	await Ticks.run(60 * 40, 0, 8)
	assert_eq(system.step_ticks, QUIET)
	assert_lt(craft.linear_velocity.length(), 0.5)
	assert_lt(craft.angular_velocity.length(), 0.05)
