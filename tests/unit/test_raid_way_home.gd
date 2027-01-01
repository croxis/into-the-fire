extends GutTest
## Raiders left in a star system after a raid get home by its gate (owner, 2026-12-31): out to
## hyperspace, and to their carrier beside the beam. Flown by the NPCs' own brains, from whatever
## the raid left them in: over or not, damaged, the gate recharging or letting a trader out.

const Ticks := preload("res://tests/unit/ticks.gd")
const FIGHTER := &"b5:raider_fighter"
const SOL := Vector3(10_000, 2000, -5000)
const RAN := SOL + Vector3(180_000, 0, 240_000)

var galaxy: Galaxy
var hyperspace: System
var sol: System
var gate: SpaceObject
var drive: JumpDrive
var raiders: Faction
var ea: Faction
var carrier: Ship
var way := (RAN - SOL).normalized()
var _saved_tick := 0
var _tick := 0
var _destroyed: Array[String] = []


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 100
	NetworkTime._tick = _tick
	_destroyed.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	ea = galaxy.factions.create("Earth Alliance", true)
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	raiders.doctrine = FactionDoctrine.new()
	raiders.doctrine.raid_fighters = 3
	raiders.doctrine.retreat_when_hull_percent = 0.25
	sol = _system("Sol", SOL)
	_system("Ran", RAN)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	gate = NpcTravel.gate_near(sol, Vector3.ZERO)
	drive = gate.get_component(JumpDrive)
	carrier = _carrier("Carrier", hyperspace, SOL + way * 50_000.0 + Vector3.UP * 3300.0)
	CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine).next_tick = 1_000_000  # No other raid meanwhile.
	CommanderRaid._scouts_clock(galaxy, raiders).next_tick = 1_000_000


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _system(title: String, point: Vector3) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)
	return s


func _carrier(title: String, where: System, at: Vector3) -> Ship:
	var c: Ship = Content.instantiate(&"b5:raider_carrier")
	c.ship_id = galaxy.ids.next_ship()
	c.name = title
	where.add_ship(c)
	c.place(Transform3D(Basis(), at))
	c.faction_id = raiders.faction_id
	for seat in ["Bridge", "Helm", "DeckControl"]:
		var who := c.spawn_crew(Character.pilot_data(seat, raiders.faction_id, 3, galaxy.ids.next_pilot()))
		(c.get_node("Consoles/" + seat) as Console).occupy(who)
	return c


## A Raider of the carrier's air group out in a fighter at [param local], in the frame of the gate's mouth.
func _raider(local: Vector3, velocity := Vector3.ZERO) -> Character:
	var mouth := (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()
	var ship: Ship = Content.instantiate(FIGHTER)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = "Raider %d" % ship.ship_id
	sol.add_ship(ship)
	ship.place(Transform3D(mouth.basis, mouth * local))
	ship.linear_velocity = mouth.basis * velocity
	ship.faction_id = raiders.faction_id
	ship.destroyed.connect(func(o: SpaceObject) -> void: _destroyed.append(String(o.name)))
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(carrier.ship_id, "Raider Wing", id)
	var pilot := ship.spawn_crew(Character.pilot_data("Raider %d" % id, raiders.faction_id, 0, id))
	galaxy.state.air_groups.tag(pilot)
	assert_true((ship.get_node("Consoles/Cockpit") as Console).occupy(pilot))
	return pilot


## The RAID order [param pilots] are out on, over for the reason [param ended] unless that is empty.
func _raid(pilots: Array[Character], ended := "prey has given up its cargo") -> Objective:
	var raid := CommanderRaid._give(galaxy, Objective.Type.RAID, 0, carrier, pilots, {
		"prey_id": 999_999,
		"beacon": SOL,
		"out": way,
		"position": SOL + way * 50_000.0 + Vector3.UP * 300.0,
		"places": pilots.map(func(c: Character) -> int: return c.pilot_id),
		"sent": pilots.size(),
		"since": _tick,
		"seen": _tick,
		"seen_at": SOL + way * 25_000.0,
		"seen_speed": 500.0,
	}, "Raid a shuttle")
	assert_eq(raid.claims.size(), pilots.size())
	if ended:
		raid.params.ended = ended
	return raid


func _fly(seconds: float, per_frame := 10) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, per_frame)
		_tick += 20
	NetworkTime._tick = _tick


func _ship_of(pilot_id: int) -> Ship:
	var pilot := galaxy.zones.character_by_pilot_id(pilot_id)
	return pilot.current_ship if pilot else null


func _is_home(pilot_id: int) -> bool:
	return _ship_of(pilot_id) == carrier


## Flies until all of [param ids] are aboard the carrier, for at most [param seconds].
func _until_home(ids: Array, seconds: float) -> void:
	var from := _tick
	var said := {}
	while _tick < from + seconds * 60.0 and _destroyed.is_empty() and not ids.all(_is_home):
		await _fly(1.0)
		for id: int in ids:
			var ship := _ship_of(id)
			var where := "gone" if ship == null else "aboard" if ship == carrier else String(System.find_for(ship).name)
			if said.get(id, "") != where:
				said[id] = where
				gut.p("%d s: pilot %d %s" % [(_tick - from) / 60, id, where])
	assert_eq(_destroyed, [] as Array[String])
	assert_true(ids.all(_is_home), "all aboard their carrier")


func _ids(pilots: Array[Character]) -> Array:
	return pilots.map(func(c: Character) -> int: return c.pilot_id)


# Flown -----------------------------------------------------------------------

func test_a_raid_that_is_over_gets_home_through_the_gate() -> void:
	# Where a chase leaves them: ahead of the gate, going away from it, and one behind it.
	var pilots: Array[Character] = [_raider(Vector3(300, 0, 9000), Vector3(0, 0, 300)),
			_raider(Vector3(-2500, 800, 8000), Vector3(0, 0, 250)), _raider(Vector3(4000, 0, -6000))]
	var ids := _ids(pilots)
	var raid := _raid(pilots)
	await _until_home(ids, 900.0)
	assert_true(raid.is_closed(), "the next raid may go")


func test_with_the_gate_recharging_they_wait_away_from_it_for_the_next_opening() -> void:
	assert_true(drive.open(_tick))
	assert_true(drive.close(_tick + 1))
	var pilots: Array[Character] = [_raider(Vector3(200, 0, 2500)), _raider(Vector3(-400, 0, 3000))]
	pilots[1].current_ship.health = roundi(pilots[1].current_ship.max_health * 0.2)  # Too damaged to fight.
	var ids := _ids(pilots)
	_raid(pilots, "")  # Not known to be over: nothing keeps them there.
	var furthest := 0.0
	while drive.recharge_left(_tick) > 0:
		await _fly(1.0)
		for id: int in ids:
			furthest = maxf(furthest, _ship_of(id).global_position.distance_to(gate.global_position))
	gut.p("%.1f km from the gate at most" % (furthest / 1000.0))
	assert_gt(furthest, 9500.0, "away from the gate: where ships wait for it is 7.6 km from its middle")
	await _fly(45.0)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "back in time for the next opening")
	await _until_home(ids, 900.0)


func test_a_trader_who_gets_the_gate_first_costs_them_an_opening_and_no_more() -> void:
	# Waiting at the gate already when it opens, for a ship on its way out.
	var trader: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	trader.ship_id = galaxy.ids.next_ship()
	trader.name = "Trader"
	hyperspace.add_ship(trader)
	trader.place(Transform3D(Basis.looking_at(-way), SOL + way * 10_500.0))
	trader.linear_velocity = -way * 250.0
	trader.faction_id = ea.faction_id
	trader.destroyed.connect(func(o: SpaceObject) -> void: _destroyed.append(String(o.name)))
	var who := trader.spawn_crew(Character.pilot_data("Trader", ea.faction_id, 1, galaxy.ids.next_pilot()))
	ShipLaunch.helm_console(trader).occupy(who)
	var trader_id := who.pilot_id  # The jump makes a new character.
	galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, trader_id, ea.faction_id, {"destination": "Sol"}, "Travel to Sol")
	var pilots: Array[Character] = [_raider(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE + 2500)),
			_raider(Vector3(600, 0, NpcTravel.APPROACH_DISTANCE + 2500))]
	var ids := _ids(pilots)
	_raid(pilots)
	var out := false
	var nearest := INF
	while not out and _tick < 60 * 200 and _destroyed.is_empty():
		await _fly(1.0, 4)
		out = System.find_for(_ship_of(trader_id)) == sol
		if drive.is_inbound():
			for id: int in ids:
				nearest = minf(nearest, _ship_of(id).global_position.distance_to(drive.jump_point().global_position) \
						if drive.jump_point() else INF)
	assert_true(out, "the trader came out")
	gut.p("trader out at %d s, Raiders no nearer than %.1f km to the mouth" % [(_tick - 100) / 60, nearest / 1000.0])
	await _until_home(ids, 900.0)


func test_one_the_raid_forgot_is_called_home_by_its_commander() -> void:
	var pilots: Array[Character] = [_raider(Vector3(0, 0, 6000))]
	await _until_home(_ids(pilots), 900.0)


# The rules --------------------------------------------------------------------

func test_when_they_keep_away_from_the_gate() -> void:
	var ship := _raider(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE)).current_ship
	assert_false(RaidDuty.keeps_away(ship, gate, false), "ready")
	assert_true(drive.open(_tick, JumpVortex.Direction.ENTRY))
	assert_false(RaidDuty.keeps_away(ship, gate, false), "open, and it is there")
	assert_true(drive.close(_tick))
	assert_true(RaidDuty.keeps_away(ship, gate, false), "two minutes to wait")
	NetworkTime._tick = _tick + drive.recharge_ticks() - 60 * 50
	assert_false(RaidDuty.keeps_away(ship, gate, false), "50 s: not worth going away for")
	assert_true(RaidDuty.keeps_away(ship, gate, true), "but one that is away stays there")
	NetworkTime._tick = _tick + drive.recharge_ticks()
	assert_false(RaidDuty.keeps_away(ship, gate, true), "ready again")


func test_one_away_from_the_gate_sets_out_in_time_and_not_for_an_opening_it_would_miss() -> void:
	var ship := _raider(Vector3(12_000, 0, 0)).current_ship
	assert_true(drive.open(_tick, JumpVortex.Direction.ENTRY))
	assert_true(RaidDuty.keeps_away(ship, gate, true), "opened by another: closed before it gets there")
	assert_true(drive.close(_tick))
	assert_true(RaidDuty.keeps_away(ship, gate, true))
	NetworkTime._tick = _tick + drive.recharge_ticks() - 60 * 60
	assert_false(RaidDuty.keeps_away(ship, gate, true), "a minute left: about as long as it flies")


func test_they_keep_away_while_a_ship_comes_out() -> void:
	var ship := _raider(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE)).current_ship
	assert_true(drive.open_from_hyperspace(_tick, Transform3D(Basis(), SOL)))
	assert_true(RaidDuty.keeps_away(ship, gate, false))
	assert_true(RaidDuty.keeps_away(ship, gate, true))
	var far := _raider(Vector3(12_000, 0, 9000)).current_ship
	assert_true(RaidDuty.keeps_away(far, gate, false), "one on its way there too")


func test_too_far_off_to_ask_the_gate_they_do_not_know_that_it_recharges() -> void:
	var ship := _raider(Vector3(0, 0, 60_000)).current_ship
	assert_true(drive.open(_tick))
	assert_true(drive.close(_tick + 1))
	assert_false(RaidDuty.keeps_away(ship, gate, false), "it flies there and finds out")


func test_where_they_wait_is_beside_the_gate_out_of_sight_of_ships_there() -> void:
	var mouth := (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()
	for local: Vector3 in [Vector3(0, 0, 2000), Vector3(-3000, 0, 5000), Vector3(0, 900, -4000)]:
		var ship := _raider(local).current_ship
		var at := RaidDuty.place_away(ship, gate, 0)
		assert_gt(at.distance_to(gate.global_position), CargoAlarm.SEEN_WITHIN)
		assert_almost_eq((at - gate.global_position).dot(mouth.basis.z), 0.0, 1.0, "not where ships come out")
		if absf(local.x) + absf(local.y) > 0.0:
			assert_gt((at - gate.global_position).dot(mouth.basis * Vector3(local.x, local.y, 0)), 0.0, "on its own side")
		assert_gt(RaidDuty.place_away(ship, gate, 1).distance_to(at), 100.0, "each its own")


func test_with_no_gate_left_the_raid_goes_on_without_them() -> void:
	var pilots: Array[Character] = [_raider(Vector3(0, 0, 5000))]
	var raid := _raid(pilots)
	assert_false(RaidDuty.is_cut_off(pilots[0], galaxy, raid))
	gate.queue_free()
	assert_true(RaidDuty.is_cut_off(pilots[0], galaxy, raid))
	TreeRunner.of(preload("res://ai/trees/raid.tres"), pilots[0]).tick(2)
	assert_true(raid.is_closed(), "or no raid would ever follow")
	assert_eq(galaxy.state.objectives.assigned_to(pilots[0].pilot_id), [] as Array[Objective], "nowhere to dock")


func test_with_their_carrier_gone_they_dock_at_one_in_the_system() -> void:
	var pilots: Array[Character] = [_raider(Vector3(0, 0, 5000))]
	var raid := _raid(pilots)
	var other := _carrier("Other", sol, gate.global_position + Vector3(0, 30_000, 0))
	assert_false(RaidDuty.is_cut_off(pilots[0], galaxy, raid), "its own is still there")
	carrier.queue_free()
	assert_true(RaidDuty.is_cut_off(pilots[0], galaxy, raid))
	TreeRunner.of(preload("res://ai/trees/raid.tres"), pilots[0]).tick(2)
	var orders := galaxy.state.objectives.assigned_to(pilots[0].pilot_id)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].params.carrier_id, other.ship_id)


func test_only_strays_are_called_home() -> void:
	var busy := _raider(Vector3(0, 0, 5000))
	_raid([busy] as Array[Character])
	var stray := _raider(Vector3(0, 0, 7000))
	CommanderRaid.call_strays_home(galaxy, carrier)
	assert_eq(galaxy.state.objectives.assigned_to(busy.pilot_id), [] as Array[Objective])
	var orders := galaxy.state.objectives.assigned_to(stray.pilot_id)
	assert_eq(orders.map(func(o: Objective) -> int: return o.type), [Objective.Type.TRAVEL, Objective.Type.DOCK])
	CommanderRaid.call_strays_home(galaxy, carrier)
	assert_eq(galaxy.state.objectives.assigned_to(stray.pilot_id).size(), 2, "once")
	var docked := _raider(Vector3(0, 0, 9000))
	docked.current_ship.queue_free()  # As in the tick after it docked: its pilot is still there.
	CommanderRaid.call_strays_home(galaxy, carrier)
	assert_eq(galaxy.state.objectives.assigned_to(docked.pilot_id), [] as Array[Objective])
