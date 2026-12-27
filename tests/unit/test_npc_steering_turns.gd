extends GutTest
## How often an NPC pilot steers (AiPilot.input_at): every second tick, NPCs in turn, its helm
## keeping what it was given in between while its ship flies on every tick. A system without a
## player already runs in long steps, and there it steers at each. Players are not touched.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")
const EVERY := AiPilot.STEER_TICKS

var galaxy: Galaxy
var system: System
var ea: Faction


## Notes the ticks it was asked at, and pushes a little differently each time.
class Noted extends Manoeuvre:
	var at: Array[int] = []

	func steer(_ship: Ship) -> Array[Vector3]:
		at.append(NetworkTime.tick)
		return [Vector3(0, 0, -0.01 * (at.size() % 50 + 1)), Vector3.ZERO]

	func keeps_out_of_vortices() -> bool:
		return false


func before_each() -> void:
	galaxy = Build.galaxy(self)
	system = Build.system(galaxy, "Here")
	ea = galaxy.factions.create("Earth Alliance")


func _pilot(fury: Ship, who := "Ivanova") -> Character:
	var pilot := Build.npc(galaxy, fury, who)
	if pilot.current_console == null:
		ShipLaunch.helm_console(fury).occupy(pilot)
	return pilot


func _helm(fury: Ship) -> HelmCapability:
	return ShipLaunch.helm_console(fury).get_capability(HelmCapability) as HelmCapability


func _note(pilot: Character) -> Noted:
	var noted := Noted.new()
	pilot.ai_pilot._start(noted)
	return noted


# NPCs ------------------------------------------------------------------------

func test_an_npc_steers_every_second_tick() -> void:
	var noted := _note(_pilot(Build.starfury(galaxy, system, ea)))
	await Ticks.run(20, 100)
	noted.at.clear()
	await Ticks.run(20, 120)
	assert_eq(noted.at.size(), 20 / EVERY)
	for i in range(1, noted.at.size()):
		assert_eq(noted.at[i] - noted.at[i - 1], EVERY)


func test_its_helm_keeps_the_input_and_its_ship_flies_on_every_tick() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var noted := _note(_pilot(fury))
	await Ticks.run(2, 98)
	for tick in range(100, 120):
		var asked := noted.at.size()
		var had := _helm(fury).throttle
		var speed := fury.linear_velocity.length()
		await Ticks.run(1, tick)
		assert_eq(_helm(fury).throttle != had, noted.at.size() > asked, "new input only when it steers")
		assert_gt(fury.linear_velocity.length(), speed, "pushed on at tick %d" % tick)


func test_npcs_take_turns() -> void:
	var all: Array[Noted] = []
	for i in 6:
		all.append(_note(_pilot(Build.starfury(galaxy, system, ea, Vector3(1000.0 * i, 0, 0)), "Pilot %d" % i)))
	await Ticks.run(4, 96)
	for noted in all:
		noted.at.clear()
	await Ticks.run(20, 100)
	for tick in range(100, 120):
		assert_eq(all.filter(func(n: Noted) -> bool: return tick in n.at).size(), 6 / EVERY, "at tick %d" % tick)


func test_an_npc_steers_as_soon_as_it_takes_a_helm() -> void:
	for i in EVERY:
		var fury := Build.starfury(galaxy, system, ea, Vector3(1000.0 * i, 0, 0))
		var noted := _note(_pilot(fury, "Pilot %d" % i))
		await Ticks.run(1, 100)
		assert_eq(noted.at, [100] as Array[int], "whoever's turn it is")


## Flight assist writes what it adds back into the helm: held, that would count as the pilot's own.
func test_what_flight_assist_adds_is_not_kept() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	_pilot(fury).ai_pilot._start(Manoeuvre.new())  # Hands off.
	var helm := _helm(fury)
	helm.autobreak = true
	for tick in range(100, 106):
		fury.linear_velocity = Vector3(1, 0, 0) if tick % 2 == 0 else Vector3(-1, 0, 0)
		await Ticks.run(1, tick)
		assert_eq(signf(helm.throttle.x), -1.0 if tick % 2 == 0 else 1.0, "against its motion now, tick %d" % tick)


func test_in_a_system_without_a_player_it_steers_at_every_long_step() -> void:
	galaxy.zone_stepper.quiet_ticks = 4
	var all: Array[Noted] = []
	for i in EVERY:
		all.append(_note(_pilot(Build.starfury(galaxy, system, ea, Vector3(1000.0 * i, 0, 0)), "Pilot %d" % i)))
	await Ticks.run(8, 96)
	for noted in all:
		noted.at.clear()
	await Ticks.run(16, 104)
	for noted in all:
		assert_eq(noted.at, [104, 108, 112, 116] as Array[int])


func test_once_a_player_arrives_it_steers_every_second_tick_again() -> void:
	galaxy.zone_stepper.quiet_ticks = 4
	var fury := Build.starfury(galaxy, system, ea)
	var noted := _note(_pilot(fury))
	await Ticks.run(8, 96)
	Build.player(galaxy, Build.starfury(galaxy, system, ea, Vector3(1000, 0, 0)), "Sinclair")
	await Ticks.run(4, 104)  # The rate changes between steps.
	noted.at.clear()
	await Ticks.run(12, 108)
	assert_eq(system.step_ticks, 1)
	assert_eq(noted.at.size(), 12 / EVERY, "%s" % [noted.at])


## What it gives is for one ship and the tick after: never for another ship, nor after a gap or a
## clock set back.
func test_what_it_kept_is_not_given_to_another_ship_or_later() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var other := Build.starfury(galaxy, system, ea, Vector3(1000, 0, 0))
	for change: Array in [[fury, 101, false], [other, 101, true], [fury, 103, true], [fury, 99, true]]:
		var pilot := AiPilot.new()
		var noted := Noted.new()
		pilot._start(noted)
		pilot.input_at(fury, 100, 1, 0)  # Its turn is the even ticks.
		noted.at.clear()
		pilot.input_at(change[0], change[1], 1, 0)
		assert_eq(noted.at.size() == 1, change[2], "%s at tick %d" % [change[0].name, change[1]])


func test_it_keeps_the_trigger_pulled_until_it_steers_again() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var enemy := Build.ship(galaxy, system, &"b5:raider_fighter", ea, Vector3(0, 0, -800))
	await Ticks.run(1, 98)
	var pilot := AiPilot.new()
	pilot.engage(enemy)
	pilot.input_at(fury, 100, 1, 0)
	assert_true(pilot.wants_fire(), "dead ahead")
	pilot.input_at(fury, 101, 1, 0)
	assert_true(pilot.wants_fire())
	pilot.disengage()
	assert_false(pilot.wants_fire(), "at once when told to stop")


func test_a_craft_flown_for_an_absent_player_is_steered_like_an_npcs() -> void:
	var player := Build.player(galaxy, Build.starfury(galaxy, system, ea), "Ivanova")
	player.pilot_disconnected()
	player.set_ai_flies(true)
	var noted := _note(player)
	await Ticks.run(4, 96)
	noted.at.clear()
	await Ticks.run(12, 100)
	assert_eq(noted.at.size(), 12 / EVERY)


# What counts time between steerings --------------------------------------------

func test_it_looks_for_hulls_as_often_as_before() -> void:
	for quiet: int in [1, 4]:
		galaxy.zone_stepper.quiet_ticks = quiet
		var pilot := _pilot(Build.starfury(galaxy, system, ea, Vector3(0, 9000.0 * quiet, 0)))
		pilot.ai_pilot.fly_to(Vector3(0, 0, -50_000))
		await Ticks.run(8, 96)
		var before: int = pilot.ai_pilot._detour._look_in
		await Ticks.run(8, 104)
		assert_eq(before - pilot.ai_pilot._detour._look_in, 8, "eight ticks in eight ticks, long steps of %d" % quiet)


func test_the_aim_error_adds_up_as_fast_as_before() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var enemy := Build.ship(galaxy, system, &"b5:raider_fighter", ea, Vector3(10, 0, -900))
	var sums: Array[float] = []
	for ticks: int in [1, EVERY]:
		var fight := GunFight.new(enemy)
		var detour := HullDetour.new()
		detour.ticks = ticks
		await Ticks.run(1, 100)
		fight.steer(fury, enemy, detour, 250.0)
		sums.append(fight._aim_integral.length())
	assert_gt(sums[0], 0.0)
	assert_almost_eq(sums[1], sums[0] * EVERY, sums[0] * 0.01)


func test_holding_its_heading_counts_until_it_steers_again() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var pilot := _pilot(fury)
	pilot.ai_pilot.fly_to(fury.global_position)
	pilot.ai_pilot.face(Vector3.FORWARD)
	await Ticks.run(4, 100)
	var clock := NetworkTime._tick
	for tick in range(104, 110):
		await Ticks.run(1, tick)
		NetworkTime._tick = tick + 1
		assert_true(pilot.ai_pilot.is_steady(), "at tick %d" % tick)
	NetworkTime._tick = clock


# Players ---------------------------------------------------------------------

func test_a_players_helm_gets_their_input_every_tick() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var player := Build.player(galaxy, fury, "Ivanova")
	for tick in range(100, 110):
		player.inputs.throttle = Vector3(0, 0, -0.05 * (tick - 99))
		await Ticks.run(1, tick)
		assert_almost_eq(_helm(fury).throttle.z, player.inputs.throttle.z, 1e-6, "tick %d" % tick)


func test_a_player_on_another_machine_uses_one_input_a_tick() -> void:
	var fury := Build.starfury(galaxy, system, ea)
	var player := Build.player(galaxy, fury, "Ivanova")
	player.multiplayer_id = 77
	for tick in range(100, 116):
		player.input_channel.receive([InputChannel.make_record(tick, Vector3(0, 0, -0.05 * (tick - 99)), Vector3.ZERO)])
	var given: Array[float] = []
	for tick in range(100, 110):
		await Ticks.run(1, tick)
		given.append(_helm(fury).throttle.z)
	var used := given.duplicate()
	used.sort()
	used.reverse()
	assert_eq(given, used)
	for i in range(1, given.size()):
		assert_ne(given[i], given[i - 1], "a new one each tick: %s" % [given])
