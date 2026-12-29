extends GutTest
## A ship in hyperspace that detects no nav beacon and no other ship is lost, and after a
## minute it is gone with its cargo (owner, 2026-12-28; LostInHyperspace). Finding either
## in time ends the countdown.

const Build := preload("res://tests/unit/build.gd")
const RAN := Vector3.ZERO
const SOL := Vector3(-100000, 0, 0)
const MIDDLE := Vector3(-50000, 0, 0)  # Outside both halos.
const NOWHERE := Vector3(-50000, 40000, 0)  # 40 km off the beam.
const MINUTE := 60 * 60  # Ticks.

var galaxy: Galaxy
var ran: System
var hyperspace: System
var ea: Faction
var _clock: int


func before_each() -> void:
	_clock = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = Build.galaxy(self)
	ran = Build.system(galaxy, "Ran", RAN)
	Build.system(galaxy, "Sol", SOL)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	ea = galaxy.factions.create("EA")


func after_each() -> void:
	NetworkTime._tick = _clock


## The zone's sensor sweep, [param after] ticks on.
func _sweep(after := 0) -> void:
	NetworkTime._tick += after
	hyperspace.ship_scanner_check()


func test_the_zone_says_how_long() -> void:
	assert_eq(hyperspace.lost_after_seconds, 60.0, "owner: start with 60")
	assert_eq(ran.lost_after_seconds, 0.0, "0: nobody gets lost in normal space")


func test_on_the_beam_or_in_a_halo_nobody_is_lost() -> void:
	for at: Vector3 in [MIDDLE, MIDDLE + Vector3(0, 2900, 0), SOL + Vector3(0, 29000, 0)]:
		var ship := Build.starfury(galaxy, hyperspace, ea, at)
		_sweep()
		assert_false(ship.lost.is_lost(), str(at))
		ship.free()


func test_away_from_everything_the_countdown_runs_and_the_ship_is_destroyed() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	watch_signals(ship)
	_sweep()
	assert_true(ship.lost.is_lost())
	assert_eq(ship.lost.seconds_left(NetworkTime.tick), 60)
	_sweep(MINUTE / 2)
	assert_eq(ship.lost.seconds_left(NetworkTime.tick), 30, "it goes on, not starts again")
	_sweep(MINUTE / 2 - 1)
	assert_signal_not_emitted(ship, "destroyed")
	_sweep(1)
	assert_signal_emit_count(ship, "destroyed", 1)
	assert_true(ship.is_queued_for_deletion())


func test_back_on_the_beam_it_is_cancelled_and_starts_afresh() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	_sweep()
	ship.place(Transform3D(Basis(), MIDDLE))
	_sweep(MINUTE - 10)
	assert_false(ship.lost.is_lost())
	ship.place(Transform3D(Basis(), NOWHERE))
	_sweep(MINUTE)
	assert_eq(ship.lost.seconds_left(NetworkTime.tick), 60)
	assert_false(ship.is_queued_for_deletion())


func test_detecting_a_ship_of_any_side_cancels_it() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	_sweep()
	assert_true(ship.lost.is_lost())
	var other := Build.starfury(galaxy, hyperspace, galaxy.factions.create("Raiders"), NOWHERE + Vector3(1000, 0, 0))
	_sweep(60)
	assert_false(ship.lost.is_lost())
	other.free()
	_sweep(60)
	assert_true(ship.lost.is_lost(), "gone again")


func test_a_cargo_container_is_no_bearing() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	var container := Content.instantiate(CargoDump.CONTAINER) as SpaceObject
	hyperspace.add_object(container)
	container.place(Transform3D(Basis(), NOWHERE + Vector3(500, 0, 0)))
	_sweep()
	assert_has(ship.detected_ships, container)
	assert_true(ship.lost.is_lost())


func test_its_cargo_goes_with_it() -> void:
	var ship := Build.ship(galaxy, hyperspace, &"b5:ea_shuttle_cargo", ea, NOWHERE)
	ship.cargo.add(&"b5:water", 10)
	assert_gt(ship.cargo.units(&"b5:water"), 0)
	_sweep()
	_sweep(MINUTE)
	assert_true(ship.is_queued_for_deletion())
	for o in hyperspace.get_objects():
		assert_null(o.get_component(DumpedCargo), "no container is left")


func test_a_player_comes_back_by_the_respawn_rules() -> void:
	var home := Build.station(galaxy, ran, "Home", ea)
	home.has_spawn_points = true
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	var player := Build.player(galaxy, ship, "Ann")
	var id: int = player.get_player_id()
	_sweep()
	_sweep(MINUTE)
	var back := home.get_crew().filter(func(c: Character) -> bool: return c.get_player_id() == id)
	assert_eq(back.size(), 1, "aboard their side's station, in another system")


func test_the_player_is_aboard_there_when_clients_are_told_what_they_know() -> void:
	# Playtest, 2026-12-28: the first refresh found their old character, still aboard the lost ship. Their
	# client wasn't sent the station yet, and its view and ready room HUD, sent next, found nothing there.
	# Only for a home after hyperspace among the zones: characters are looked for in tree order.
	var home := Build.station(galaxy, Build.system(galaxy, "Io", RAN), "Home", ea)
	home.has_spawn_points = true
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	var id: int = Build.player(galaxy, ship, "Ann").get_player_id()
	var aboard: Array[Ship] = []
	galaxy.interest_refreshed.connect(func() -> void:
			aboard.append(galaxy.zones.player_character(id).current_ship))
	ship.destroy()
	assert_gt(aboard.size(), 0, "told as they come back")
	assert_eq(aboard.filter(func(s: Ship) -> bool: return s != home), [], "never aboard the lost ship")


func test_a_ship_on_a_vortex_ride_is_not_lost() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	ship.rides.exit = VortexRide.out_of(Transform3D(Basis(), NOWHERE), Vector2.ZERO, 9500.0, 200.0, 1000, 90)
	ship.rides._exit_over = false
	assert_true(ship.rides.is_on())
	_sweep()
	assert_false(ship.lost.is_lost())


func test_hyperspace_without_beacons_loses_nobody() -> void:
	# A scenario without places in hyperspace: there is nothing to find.
	for o in hyperspace.get_objects():
		o.free()
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	_sweep()
	assert_false(ship.lost.is_lost())


func test_the_raider_carrier_finds_its_way_between_the_beams() -> void:
	# It crosses from beam to beam for up to half an hour (CommanderProwl).
	var carrier := Build.ship(galaxy, hyperspace, &"b5:raider_carrier", ea, NOWHERE)
	_sweep()
	assert_false(carrier.lost.is_lost())


func test_a_raider_scout_still_reads_the_beam_from_its_post() -> void:
	var scout := Build.ship(galaxy, hyperspace, &"b5:raider_fighter", ea,
			MIDDLE + Vector3(0, CommanderRaid.SCOUT_ASIDE + 500.0, 0))
	_sweep()
	assert_false(scout.lost.is_lost(), "with 500 m to spare for the currents")


# --- The HUD -------------------------------------------------------------------

func test_the_hud_counts_down() -> void:
	var ship := Build.starfury(galaxy, hyperspace, ea, NOWHERE)
	assert_eq(LostLabel.text_for(ship, NetworkTime.tick), "")
	assert_eq(LostLabel.text_for(null, NetworkTime.tick), "")
	_sweep()
	assert_string_contains(LostLabel.text_for(ship, NetworkTime.tick), "1:00")
	assert_string_contains(LostLabel.text_for(ship, NetworkTime.tick + 51 * 60), "0:09")


func test_the_players_layer_has_it() -> void:
	var hud := HudLayer.new()
	autofree(hud)
	assert_true(hud.get_children().any(func(n: Node) -> bool: return n is LostLabel))
