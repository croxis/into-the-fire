extends GutTest
## Raids on the hyperspace beam (#74; owner, 2026-12-24): when a Raider carrier's
## commander sends a scout and a raid, at whom, and when the raid is over
## (CommanderRaid, RaidDuty). Flown: test_raid_flight.gd.

const FIGHTER := &"b5:raider_fighter"
const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const SOL := Vector3(10_000, 2000, -5000)
const RAN := SOL + Vector3(180_000, 0, 240_000)

var galaxy: Galaxy
var hyperspace: System
var raiders: Faction
var ea: Faction
var carrier: Ship
var captain: Character
var way := (RAN - SOL).normalized()
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	raiders.doctrine = FactionDoctrine.new()
	raiders.doctrine.raid_fighters = 3
	raiders.doctrine.retreat_when_hull_percent = 0.25
	_system("Sol", SOL)
	_system("Ran", RAN)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = _carrier("Carrier", 50_000.0)
	captain = _command(carrier)
	_clock().next_tick = 0  # A raid may go.


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _system(title: String, point: Vector3) -> void:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)


## A Raider carrier beside the beam [param out] metres from Sol's beacon, with four
## pilots and fighters.
func _carrier(title: String, out: float) -> Ship:
	var c: Ship = Content.instantiate(&"b5:raider_carrier")
	c.ship_id = galaxy.ids.next_ship()
	c.name = title
	hyperspace.add_ship(c)
	c.place(Transform3D(Basis(), SOL + way * out + Vector3.UP * 3300.0))
	c.faction_id = raiders.faction_id
	for i in 4:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = FIGHTER
		(c.get_component(ShipStorage) as ShipStorage).stored().append(r)
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(c.ship_id, "Raider Wing", id)
		galaxy.state.air_groups.tag(c.spawn_crew(Character.pilot_data("%s pilot %d" % [title, i], raiders.faction_id, 0, id)))
	return c


func _command(c: Ship) -> Character:
	var who := c.spawn_crew(Character.pilot_data("Captain", raiders.faction_id, 3, galaxy.ids.next_pilot()))
	assert_true((c.get_node("Consoles/Bridge") as Console).occupy(who))
	return who


func _clock() -> ArrivalClock:
	return CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine)


func _ship(id: StringName, faction: Faction, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	s.name = "%s %d" % [id.get_slice(":", 1), s.ship_id]
	hyperspace.add_ship(s)
	s.place(Transform3D(Basis(), at))
	s.linear_velocity = velocity
	s.faction_id = faction.faction_id
	return s


## A cargo shuttle [param out] metres from Sol's beacon on its way there (away with a
## negative speed), seen by the Raiders unless [param seen] is false.
func _shuttle(out := 220_000.0, speed := 1200.0, seen := true, of: Faction = null) -> Ship:
	var s := _ship(SHUTTLE, of if of else ea, SOL + way * out, -way * speed)
	if seen:
		_see(s)
	return s


func _see(ship: Ship) -> void:
	carrier.detected_ships.append(ship)


## [param who], commander of [param c], looks at its raids: the order posted, or null.
func _think(c := carrier, who: Character = null) -> Objective:
	who = who if who else captain
	assert_eq(who.current_ship, c)
	var before := galaxy.state.objectives.all()
	TreeRunner.of(preload("res://ai/trees/send_raids.tres"), who).tick()
	for o in galaxy.state.objectives.all():
		if not o in before:
			return o
	return null


func _pilot(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


## Takes the raid's pilots [param raid] out into fighters beside [param at].
func _fly(raid: Objective, at: Vector3) -> void:
	for id: int in raid.claims.duplicate():
		var fighter := _ship(FIGHTER, raiders, at + Vector3(500 * id, 0, 0))
		var data := _pilot(id).serialize()
		_pilot(id).free()
		var out := fighter.spawn_crew(data)
		galaxy.state.air_groups.tag(out)
		(fighter.get_node("Consoles/Cockpit") as Console).occupy(out)


# When --------------------------------------------------------------------------

func test_a_raid_goes_for_a_shuttle_bound_for_the_nearer_beacon() -> void:
	var shuttle := _shuttle()
	var raid := _think()
	assert_not_null(raid)
	assert_eq(raid.type, Objective.Type.RAID)
	assert_eq(raid.params.prey_id, shuttle.ship_id)
	assert_eq(raid.claims.size(), 3)
	assert_eq(raid.params.beacon, SOL)
	assert_eq(_clock().next_tick, 1000 + 30 * 60 * 60, "the next in 30 minutes")
	assert_eq(FactionDoctrine.new().raid_fighters, 0, "none unless its doctrine says so")


func test_no_raid_before_its_time_nor_a_second_one() -> void:
	_shuttle()
	_clock().next_tick = 1001
	var scout := _think()
	assert_eq(scout.type, Objective.Type.SCOUT, "only a scout yet")
	NetworkTime._tick = 1001
	assert_eq(_think().type, Objective.Type.RAID)
	_clock().next_tick = 0
	assert_null(_think(), "one at a time")


func test_a_scout_is_always_out() -> void:
	# Owner, 2026-12-25: forward scouts, whether or not a raid is due.
	_clock().next_tick = 1000 + 30 * 60 * 60
	var scout := _think()
	assert_eq(scout.type, Objective.Type.SCOUT)
	assert_eq(scout.claims.size(), 1)
	var post: Vector3 = scout.params.position
	assert_almost_eq((post - SOL).dot(way), CommanderRaid.SCOUT_OUT, 1.0)
	assert_almost_eq(hyperspace.beams.distance_from(post), CommanderRaid.SCOUT_ASIDE, 1.0, "out of sight of the beam")
	assert_null(_think(), "one is enough")


func test_the_scout_stays_out_after_the_raid() -> void:
	var scout := _think()
	var id := scout.claims[0]
	_fly(scout, SOL + way * 100_000)
	_shuttle()
	var raid := _think()
	assert_eq(raid.type, Objective.Type.RAID)
	assert_false(id in raid.claims)
	_think()
	galaxy.state.objectives.cancel(raid.id)
	_think()
	assert_false(RaidDuty.is_over(galaxy, scout), "it watches for the next")
	RaidDuty.finish(galaxy, scout, "called home")
	assert_true(id in scout.claims, "it asks for the bay only near its carrier")
	RaidDuty.leave(galaxy, scout, id)
	assert_true(scout.is_closed())
	assert_eq(galaxy.state.objectives.assigned_to(id)[0].type, Objective.Type.DOCK)


func test_a_scout_on_a_short_beam_opens_no_gate() -> void:
	# A ship within 10 km of a beacon has its gate open (BeaconRoute).
	for route in CommanderRaid.routes(galaxy):
		assert_gt((route.scout_on_beam as Vector3).distance_to(route.far), 16_000.0 - 1.0)


func test_no_raid_on_a_ship_with_more_guards_than_raiders() -> void:
	var shuttle := _shuttle()
	for i in 4:
		_see(_ship(STARFURY, ea, shuttle.global_position + Vector3(0, 300 * (i + 1), 0), shuttle.linear_velocity))
	assert_ne(_think().type, Objective.Type.RAID, "four guards, three raiders")
	carrier.detected_ships.pop_back()
	assert_eq(_think().type, Objective.Type.RAID)


func test_a_new_worlds_first_raid_may_go_after_ten_minutes() -> void:
	# Owner, 2026-12-25: at 30 it fell in a gap between shuttles, and came an hour in.
	galaxy.state.arrivals.clear()
	_shuttle()
	assert_eq(_think().type, Objective.Type.SCOUT, "only a scout yet")
	assert_null(_think())
	assert_eq(_clock().next_tick, 1000 + 10 * 60 * 60)


func test_more_carriers_do_not_mean_more_raids() -> void:
	var second := _carrier("Second", 52_000.0)
	var other := _command(second)
	_shuttle()
	assert_null(_think(second, other), "the first one's turn")
	assert_not_null(_think())
	assert_null(_think(second, other))
	NetworkTime._tick += 60 * 60 * 5
	galaxy.state.objectives.cancel(CommanderRaid.order_of(galaxy, raiders, Objective.Type.RAID).id)
	assert_null(_think(second, other), "nor just after it")
	assert_eq(_think().type, Objective.Type.SCOUT)
	assert_null(_think())


func test_the_next_carrier_takes_over_when_the_first_is_gone() -> void:
	var second := _carrier("Second", 52_000.0)
	var other := _command(second)
	assert_eq(_think().type, Objective.Type.SCOUT)
	carrier.queue_free()
	var scout := _think(second, other)
	assert_eq(scout.type, Objective.Type.SCOUT)
	assert_eq(scout.params.anchor_ship_id, second.ship_id)


func test_a_carrier_far_from_both_beacons_sends_nobody() -> void:
	carrier.place(Transform3D(Basis(), SOL + way * 150_000.0 + Vector3.UP * 3300.0))
	_shuttle(290_000.0)
	assert_null(_think())


func test_a_scout_shot_down_is_not_followed_by_another_at_once() -> void:
	var scout := _think()
	RaidDuty.lost(galaxy, scout.claims[0])
	assert_true(scout.is_closed())
	assert_null(_think())
	NetworkTime._tick += CommanderRaid.SCOUT_LOST_TICKS
	assert_eq(_think().type, Objective.Type.SCOUT)


# Whom --------------------------------------------------------------------------

func test_only_what_the_raiders_see_is_raided() -> void:
	var shuttle := _shuttle(220_000.0, 1200.0, false)
	assert_eq(_think().type, Objective.Type.SCOUT, "not seen")
	_see(shuttle)
	assert_eq(_think().type, Objective.Type.RAID)


func test_what_is_no_prey() -> void:
	var route := CommanderRaid.route_for(galaxy, carrier)
	var choose := func() -> Ship: return CommanderRaid.choose_prey(galaxy, carrier, route, 3)
	_see(_ship(STARFURY, ea, SOL + way * 100_000, -way * 1200))
	assert_null(choose.call(), "a fighter")
	_shuttle(220_000.0, 1200.0, true, raiders)
	assert_null(choose.call(), "their own")
	_shuttle(220_000.0, -1200.0)
	assert_null(choose.call(), "going away: nothing catches it")
	_shuttle(40_000.0, 700.0)
	assert_null(choose.call(), "past before they are there")
	var off := _shuttle()
	off.place(Transform3D(Basis(), off.global_position + Vector3.UP * 5000.0))
	assert_null(choose.call(), "not on the beam")
	var far := _shuttle(220_000.0, 1300.0)
	assert_eq(choose.call(), far)
	assert_eq(choose.call(), far)
	var first := _shuttle(205_000.0)
	assert_eq(choose.call(), first, "the one that comes first")


func test_a_players_shuttle_is_prey_too_but_not_a_raider_under_cover() -> void:
	var shuttle := _shuttle()
	shuttle.spawn_crew(Character.pilot_data("Player", ea.faction_id, 0, galaxy.ids.next_pilot(), 7))
	assert_eq(_think().params.prey_id, shuttle.ship_id, "no protection for new players (owner)")


# In flight ----------------------------------------------------------------------

func _raid_out() -> Array:
	var shuttle := _shuttle()
	var raid := _think()
	shuttle.place(Transform3D(Basis(), SOL + way * 25_000))
	shuttle.linear_velocity = Vector3.ZERO
	_fly(raid, SOL + way * 26_000)
	return [raid, shuttle]


func test_the_first_keeps_to_the_prey_the_others_cover() -> void:
	var out := _raid_out()
	var raid: Objective = out[0]
	var shuttle: Ship = out[1]
	assert_eq(RaidDuty.first_of(galaxy, raid), raid.params.places[0])
	for id: int in raid.claims:
		assert_eq(Engagement.pick_target(_pilot(id)), shuttle, "all keep beside it")
		_pilot(id).ai_pilot.engage(shuttle)
	var fury := _ship(STARFURY, ea, shuttle.global_position + Vector3(0, 1000, 0))
	_see(fury)
	assert_eq(Engagement.pick_target(_pilot(raid.claims[0])), shuttle)
	assert_eq(Engagement.pick_target(_pilot(raid.claims[1])), fury)
	_pilot(raid.claims[1]).ai_pilot.engage(fury)
	assert_true(RaidDuty.may_fire(_pilot(raid.claims[1])))


func test_they_take_turns_shooting() -> void:
	var out := _raid_out()
	var raid: Objective = out[0]
	for id: int in raid.claims:
		_pilot(id).ai_pilot.engage(out[1])
	var fired := {}
	for tick in 3:
		NetworkTime._tick += 1
		var firing := raid.claims.filter(func(id: int) -> bool: return RaidDuty.may_fire(_pilot(id)))
		assert_eq(firing.size(), 1, "one a tick, so the next counts its shots")
		fired[firing[0]] = true
	assert_eq(fired.size(), 3)


func test_they_take_turns_shooting_where_systems_step_slower() -> void:
	# Seen only every fourth tick (ZoneStepper.quiet_ticks): two of them would always find the first's turn.
	var out := _raid_out()
	var raid: Objective = out[0]
	RaidDuty.lost(galaxy, raid.params.places[2])
	raid.params.places = raid.params.places.slice(0, 2)
	var fired := {}
	for id: int in raid.params.places:
		_pilot(id).ai_pilot.engage(out[1])
		_pilot(id).current_ship.step_ticks = 4
	for i in 4:
		NetworkTime._tick = 100_000 + i * 4
		for id: int in raid.params.places:
			if RaidDuty.may_fire(_pilot(id)):
				fired[id] = true
	assert_eq(fired.size(), 2)


func test_the_next_takes_over_when_the_first_is_lost() -> void:
	var raid: Objective = _raid_out()[0]
	RaidDuty.lost(galaxy, raid.claims[0])
	assert_eq(RaidDuty.first_of(galaxy, raid), raid.params.places[1])
	assert_eq(raid.slots, 2, "nobody takes the place")


func test_shots_on_their_way_count_so_it_is_not_destroyed_by_accident() -> void:
	var out := _raid_out()
	var shuttle: Ship = out[1]
	var shooter := _pilot(RaidDuty.first_of(galaxy, out[0]))
	shooter.ai_pilot.engage(shuttle)
	shuttle.health = 60
	NetworkTime._tick += (3 - NetworkTime.tick % 3) % 3  # The first one's turn.
	assert_true(RaidDuty.may_fire(shooter))
	for i in 3:
		var shot := Shot.new(shuttle.global_position + Vector3(0, 0, 1000), Vector3(0, 0, -765), NetworkTime.tick, 10.0,
				shooter.current_ship)
		shot.side = raiders
		hyperspace.shots.add(shot)
	assert_false(RaidDuty.may_fire(shooter), "they may take it under the line already")


func test_it_is_let_go_after_about_half_its_cargo() -> void:
	var out := _raid_out()
	var raid: Objective = out[0]
	var shuttle: Ship = out[1]
	var pilots := raid.claims.duplicate()
	shuttle.health = 41
	assert_false(RaidDuty.is_over(galaxy, raid))
	shuttle.health = 39
	assert_eq(CargoDump.steps_passed(39, 200), 4, "four tenths dropped")
	assert_true(RaidDuty.is_over(galaxy, raid))
	assert_null(Engagement.pick_target(_pilot(pilots[0])))
	RaidDuty.finish(galaxy, raid)
	shuttle.health = 200
	assert_true(RaidDuty.is_over(galaxy, raid), "for good")
	assert_eq(raid.claims, pilots, "open until they are home")
	for id: int in pilots:
		RaidDuty.leave(galaxy, raid, id)
	assert_eq(raid.state, Objective.State.COMPLETED)
	for id: int in pilots:
		var orders := galaxy.state.objectives.assigned_to(id)
		assert_eq(orders.size(), 1)
		assert_eq(orders[0].type, Objective.Type.DOCK)
		assert_eq(orders[0].params.carrier_id, carrier.ship_id)


func test_it_is_over_when_the_prey_is_gone_or_lost_from_sight() -> void:
	var out := _raid_out()
	var raid: Objective = out[0]
	var shuttle: Ship = out[1]
	carrier.detected_ships.clear()
	assert_false(RaidDuty.is_over(galaxy, raid), "out of sight a moment")
	NetworkTime._tick += RaidDuty.LOST_TICKS + 1
	assert_eq(RaidDuty.why_over(galaxy, raid), "prey is lost")
	raid.params.seen = NetworkTime.tick
	shuttle.queue_free()
	assert_eq(RaidDuty.why_over(galaxy, raid), "prey is gone")


func test_heavy_losses_send_the_last_one_home() -> void:
	var raid: Objective = _raid_out()[0]
	RaidDuty.lost(galaxy, raid.claims[0])
	assert_false(RaidDuty.is_over(galaxy, raid))
	RaidDuty.lost(galaxy, raid.claims[0])
	assert_eq(RaidDuty.why_over(galaxy, raid), "losses are too heavy")


func test_with_the_carrier_gone_they_dock_at_another() -> void:
	var second := _carrier("Second", 52_000.0)
	var raid: Objective = _raid_out()[0]
	var id := raid.claims[0]
	carrier.queue_free()
	assert_eq(RaidDuty.why_over(galaxy, raid), "carrier is gone")
	RaidDuty.leave(galaxy, raid, id)
	assert_eq(galaxy.state.objectives.assigned_to(id)[0].params.carrier_id, second.ship_id)


func test_no_raid_lasts_longer_than_ten_minutes_even_with_the_prey_in_sight() -> void:
	var raid: Objective = _raid_out()[0]
	NetworkTime._tick += RaidDuty.LONGEST_TICKS + 1
	assert_eq(RaidDuty.why_over(galaxy, raid), "time is up", "or it would block every later one")


func test_they_work_out_when_it_comes_from_how_the_scout_saw_it() -> void:
	var raid: Objective = _raid_out()[0]
	raid.params.merge({"seen": NetworkTime.tick, "seen_at": SOL + way * 216_300, "seen_speed": 1341.0}, true)
	# Measured of a shuttle flown by its pilot: seconds on, km from the beacon.
	for row: Array in [[0, 216.3], [32, 172.8], [65, 129.4], [97, 92.4], [130, 61.6], [162, 36.9], [187, 22.5]]:
		NetworkTime._tick = int(raid.params.seen) + row[0] * 60
		var expected := RaidDuty.expected(raid)
		assert_almost_eq((expected.at - SOL).dot(way) / 1000.0, row[1], 1.5, "%s s on" % row[0])
	NetworkTime._tick += 60 * 600
	assert_almost_eq(RaidDuty.expected(raid).at, SOL, Vector3.ONE, "there, not beyond")


func test_one_just_out_of_a_gate_still_speeds_up() -> void:
	# Out of its gate at 800 m/s on a beam of 127 km (Sol to Proxima), as its pilot flew it.
	var raid: Objective = _raid_out()[0]
	raid.params.merge({"seen": NetworkTime.tick, "seen_at": SOL + way * 119_800, "seen_speed": 800.0}, true)
	for row: Array in [[36, 84.5], [48, 73.0], [60, 62.4], [72, 52.5], [84, 43.3], [96, 34.9]]:
		NetworkTime._tick = int(raid.params.seen) + row[0] * 60
		assert_almost_eq((RaidDuty.expected(raid).at - SOL).dot(way) / 1000.0, row[1], 2.5, "%s s on" % row[0])
	assert_almost_eq(CommanderRaid.seconds_left(SOL + way * 119_800, -way * 800.0,
			{"beacon": SOL, "out": way}), 75.0, 4.0, "until it is where the raid waits")


func test_a_runner_the_prey_is_hidden_from_keeps_its_speed() -> void:
	# It should be right beside them by now, but nobody sees it: turning back for the
	# waiting place would lose it for good.
	var raid: Objective = _raid_out()[0]
	var who := _pilot(raid.claims[1])
	var ship := who.current_ship
	ship.place(Transform3D(Basis.looking_at(-way), SOL + way * 40_000))
	ship.linear_velocity = -way * 650.0
	raid.params.merge({"seen": NetworkTime.tick, "seen_at": SOL + way * 41_000, "seen_speed": 690.0}, true)
	assert_true(RaidDuty.keeps_pace(ship, SOL + way * 41_000, -way * 690.0))
	assert_false(RaidDuty.keeps_pace(ship, SOL + way * 41_000, -way * 1100.0), "it only flies past")
	assert_false(RaidDuty.keeps_pace(ship, SOL + way * 60_000, -way * 690.0))
	assert_eq(_wait(who), BT.RUNNING)
	assert_false(who.ai_pilot.has_orders(), "coasts with it, not back to its place")
	ship.linear_velocity = Vector3.ZERO
	raid.params.seen_speed = 100.0
	_wait(who)
	assert_true(who.ai_pilot.has_orders(), "one that never ran goes to its place")
	assert_false(who.ai_pilot.following_beam_to(SOL), "and doesn't start a run each tick")


## One tick of [param who]'s WaitForPrey.
func _wait(who: Character) -> int:
	var tree := BehaviorTree.new()
	tree.root_task = preload("res://ai/tasks/raid/wait_for_prey.gd").new()
	return TreeRunner.of(tree, who).tick()


func test_a_runner_burns_only_when_it_must_to_be_as_fast_in_time() -> void:
	var raid: Objective = _raid_out()[0]
	var ship := _pilot(raid.claims[0]).current_ship
	var here := ship.global_position
	var prey_goes := -way * 800.0
	assert_true(RaidDuty.must_run(ship, here + way * 14_000, prey_goes), "600 m/s to gain at 2 g, and the turn")
	assert_false(RaidDuty.must_run(ship, here + way * 24_000, prey_goes), "too early")
	ship.linear_velocity = -way * 300.0
	assert_true(RaidDuty.must_burn(ship, here + way * 6000, prey_goes))
	assert_false(RaidDuty.must_burn(ship, here + way * 9000, prey_goes), "too early: it coasts")
	ship.linear_velocity = -way * 700.0
	assert_false(RaidDuty.must_burn(ship, here + way * 7000, prey_goes), "fast enough")
	assert_false(RaidDuty.comes_up(ship, here + way * 7000, prey_goes), "the fight takes over")


func test_each_turns_back_while_it_can_still_stop_before_the_gate() -> void:
	var raid: Objective = _raid_out()[0]
	var pilots := raid.claims.map(_pilot)
	for who: Character in pilots:
		who.current_ship.linear_velocity = -way * 300.0
		assert_not_null(Engagement.pick_target(who), "300 m/s, 26 km from it: time enough")
	pilots[0].current_ship.linear_velocity = -way * 900.0
	assert_null(Engagement.pick_target(pilots[0]), "three once ran on through it into Sol")
	pilots[0].current_ship.linear_velocity = Vector3.ZERO
	assert_null(Engagement.pick_target(pilots[0]), "for good")
	assert_eq(RaidDuty.first_of(galaxy, raid), pilots[1].pilot_id)
	assert_eq(RaidDuty.why_over(galaxy, raid), "", "the others go on")
	for who: Character in pilots.slice(1):
		who.current_ship.linear_velocity = -way * 900.0
		assert_null(Engagement.pick_target(who))
	assert_eq(RaidDuty.why_over(galaxy, raid), "gate is too near")


func test_those_who_turned_back_and_docked_are_no_losses() -> void:
	var raid: Objective = _raid_out()[0]
	for id: int in raid.claims.slice(0, 2):
		_pilot(id).current_ship.linear_velocity = -way * 900.0
		Engagement.pick_target(_pilot(id))
		RaidDuty.leave(galaxy, raid, id)
	assert_eq(raid.claims.size(), 1)
	assert_eq(RaidDuty.why_over(galaxy, raid), "", "the third goes on")
	RaidDuty.lost(galaxy, raid.claims[0])
	assert_true(raid.is_closed())


func test_a_pilot_brakes_and_asks_to_dock_only_when_slow() -> void:
	var raid: Objective = _raid_out()[0]
	var who := _pilot(raid.claims[0])
	var ship := who.current_ship
	raid.params.ended = "test"
	ship.place(Transform3D(Basis(), carrier.global_position + Vector3.UP * 3000))
	ship.linear_velocity = -way * 500.0
	assert_false(RaidDuty.is_back(who, carrier), "racing past: its clearance would lapse")
	ship.linear_velocity = -way * 50.0
	assert_true(RaidDuty.is_back(who, carrier))
	carrier.linear_velocity = way * 400.0
	ship.linear_velocity = way * 380.0
	assert_true(RaidDuty.is_back(who, carrier), "keeping up with a carrier a player flies fast")
	ship.place(Transform3D(Basis(), carrier.global_position + Vector3.UP * 12_000))
	assert_false(RaidDuty.is_back(who, carrier), "far off")


func test_with_no_carrier_left_in_hyperspace_they_go_to_one_elsewhere() -> void:
	var raid: Objective = _raid_out()[0]
	var id := raid.claims[0]
	var far := _carrier("Far", 20_000.0)
	hyperspace.get_node("ships").remove_child(far)
	galaxy.zones.systems()[0].add_ship(far)
	carrier.queue_free()
	RaidDuty.leave(galaxy, raid, id)
	var orders := galaxy.state.objectives.assigned_to(id)
	assert_eq(orders.size(), 2, "travel, then dock: not left out there")
	assert_eq(orders[-1].params.carrier_id, far.ship_id)


func test_a_scout_whose_carrier_can_no_longer_raid_is_called_home() -> void:
	var scout := _think()
	_fly(scout, SOL + way * 100_000)
	var second := _carrier("Second", 52_000.0)
	var other := _command(second)
	assert_null(_think(second, other), "the first one's turn")
	assert_false(RaidDuty.is_over(galaxy, scout))
	carrier.place(Transform3D(Basis(), SOL + way * 150_000))
	var theirs := _think(second, other)
	assert_true(RaidDuty.is_over(galaxy, scout))
	assert_eq(theirs.params.anchor_ship_id, second.ship_id, "each carrier has its own")


func test_a_scout_without_a_carrier_does_not_hold_up_the_others() -> void:
	var scout := _think()
	_fly(scout, SOL + way * 100_000)
	var second := _carrier("Second", 52_000.0)
	carrier.queue_free()
	assert_eq(_think(second, _command(second)).params.anchor_ship_id, second.ship_id)
	assert_true(RaidDuty.is_over(galaxy, scout))


func test_a_scout_comes_home_when_a_player_takes_command() -> void:
	var scout := _think()
	_fly(scout, SOL + way * 100_000)
	assert_false(RaidDuty.is_over(galaxy, scout))
	captain._player_pilot_id = 7
	assert_true(captain.is_player())
	assert_true(RaidDuty.is_over(galaxy, scout))


func test_no_raid_on_a_ship_with_a_warship_beside_it() -> void:
	var shuttle := _shuttle()
	_see(_ship(&"b5:hyperion", ea, shuttle.global_position + Vector3(0, 2000, 0)))
	assert_eq(_think().type, Objective.Type.SCOUT)


func test_a_prey_last_seen_turning_back_is_not_expected_beyond_the_beacon() -> void:
	var raid: Objective = _raid_out()[0]
	raid.params.merge({"seen": NetworkTime.tick, "seen_at": SOL + way * 50_000, "seen_speed": -400.0}, true)
	NetworkTime._tick += 60 * 600
	assert_between((RaidDuty.expected(raid).at - SOL).dot(way), -1.0, 50_000.0)


func test_a_hurt_pilot_on_its_way_home_counts_as_lost() -> void:
	var raid: Objective = _raid_out()[0]
	var places: Array = raid.params.places
	RaidDuty.hurt(galaxy, raid, places[0])
	assert_eq(RaidDuty.first_of(galaxy, raid), places[1])
	assert_false(RaidDuty.is_over(galaxy, raid))
	RaidDuty.hurt(galaxy, raid, places[1])
	assert_eq(RaidDuty.why_over(galaxy, raid), "losses are too heavy")


func test_the_way_home_follows_a_new_point() -> void:
	var raid: Objective = _raid_out()[0]
	var who := _pilot(raid.claims[0])
	var here := who.current_ship.global_position
	who.ai_pilot.fly_to(here)
	RaidDuty.fly_along(who, raid, here + Vector3.UP * 20_000)
	assert_eq(who.ai_pilot.current_target(), here + Vector3.UP * 20_000, "not the place it waited at")


func test_beside_its_carrier_a_pilot_flies_clear_before_it_follows_the_beam() -> void:
	var raid: Objective = _raid_out()[0]
	var who := _pilot(raid.claims[0])
	var spot := SOL + way * 80_000
	who.current_ship.place(Transform3D(Basis(), carrier.global_position + Vector3.UP * 200))
	RaidDuty.fly_along(who, raid, spot)
	assert_eq(who.ai_pilot.current_target(), spot, "a route: it goes round hulls")
	assert_false(who.ai_pilot.following_beam())
	who.current_ship.place(Transform3D(Basis(), carrier.global_position + Vector3.UP * 2000))
	RaidDuty.fly_along(who, raid, spot)
	assert_true(who.ai_pilot.following_beam())


func test_whoever_flies_the_raid_notes_the_prey_is_in_sight() -> void:
	var raid: Objective = _raid_out()[0]
	NetworkTime._tick += 600
	RaidDuty.note_seen(galaxy, raid)
	assert_eq(int(raid.params.seen), NetworkTime.tick, "a player may have the carrier's bridge")


func test_a_scout_leaves_cargo_ships_alone() -> void:
	var scout := _think()
	_fly(scout, SOL + way * 100_000)
	var who := _pilot(scout.claims[0])
	_shuttle(101_000.0)
	assert_null(Engagement.pick_target(who))
	var fury := _ship(STARFURY, ea, who.current_ship.global_position + Vector3(0, 1000, 0))
	_see(fury)
	assert_eq(Engagement.pick_target(who), fury, "but defends itself")


# What stations make of it --------------------------------------------------------

func test_raiders_seen_in_hyperspace_are_remembered_for_20_minutes() -> void:
	var fighter := _ship(FIGHTER, raiders, SOL + way * 30_000)
	ThreatMemory.remember(ea, fighter, hyperspace, 0.0)
	assert_true(ThreatMemory.in_hyperspace(ea))
	assert_eq(ea.system_threats, {}, "no system to reinforce")
	ThreatMemory.forget_old(ea, 1199.0, null)
	assert_true(ThreatMemory.in_hyperspace(ea))
	ThreatMemory.forget_old(ea, 1201.0, null)
	assert_false(ThreatMemory.in_hyperspace(ea))


func test_a_carrier_that_only_waits_there_is_not() -> void:
	ThreatMemory.remember(ea, carrier, hyperspace, 0.0)
	assert_false(ThreatMemory.in_hyperspace(ea), "every ship on the beam sees it: escorts would never stop")


# Set up -------------------------------------------------------------------------

# Guarded gates -------------------------------------------------------------------

## A ship or station of [param faction] in Sol, [param away] metres from its gate.
func _at_sols_gate(id: StringName, faction: Faction, away: float) -> Ship:
	var sol: System = galaxy.zones.get_system("Sol")
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	if s.is_station:
		sol.add_station(s)
	else:
		sol.add_ship(s)
	s.place(Transform3D(Basis(), Vector3(0, away, 0)))
	s.faction_id = faction.faction_id
	return s


func test_no_raid_where_a_hostile_station_is_by_the_gate() -> void:
	# Owner, 2026-12-31: the attack is to follow the prey out of its gate.
	assert_eq(CommanderRaid.route_for(galaxy, carrier).name, "Sol Beacon")
	var station := _at_sols_gate(&"b5:ea_trade_station", ea, 199_000.0)
	assert_true(CommanderRaid.route_for(galaxy, carrier).is_empty())
	_shuttle()
	assert_null(_think(), "nobody goes out there")
	station.place(Transform3D(Basis(), Vector3(0, 201_000, 0)))
	assert_eq(CommanderRaid.route_for(galaxy, carrier).name, "Sol Beacon", "as at Proxima, 300 km off")


func test_with_the_nearer_gate_guarded_the_other_end_of_a_short_beam_will_do() -> void:
	_system("Near", SOL + Vector3(0, 0, -80_000))  # Its raiding place is 30 km from Sol's, 20 km apart.
	for o in hyperspace.get_objects():
		if o.get_component(BeaconRoute):
			o.free()
	NavBeacons.place_all(galaxy)  # Again, with Near's.
	carrier.place(Transform3D(Basis(), SOL + Vector3(0, 3300, -48_000)))
	assert_eq(CommanderRaid.route_for(galaxy, carrier).key, "Sol Beacon from Near Beacon")
	_at_sols_gate(&"b5:ea_trade_station", ea, 50_000.0)
	assert_eq(CommanderRaid.route_for(galaxy, carrier).key, "Near Beacon from Sol Beacon")


## A Raider fighter in Sol whose sensors see [param ships], and a second of their commander's watch.
func _raider_sees(ships: Array[Ship]) -> Ship:
	var eyes := _at_sols_gate(FIGHTER, raiders, 60_000.0)
	eyes.detected_ships.append_array(ships)
	ThreatAssessment.observe(carrier, ThreatAssessment.now())
	return eyes


func test_only_a_warship_they_have_seen_stops_a_raid() -> void:
	# Owner, 2027-01-01: "Raiders know only what they can see, just like everyone else."
	var warship := _at_sols_gate(&"b5:hyperion", ea, 50_000.0)
	ThreatAssessment.observe(carrier, ThreatAssessment.now())
	assert_false(CommanderRaid.route_for(galaxy, carrier).is_empty(), "nobody saw it")
	_shuttle()
	assert_eq(_think().type, Objective.Type.RAID, "so they go")
	_raider_sees([warship])
	assert_true(CommanderRaid.route_for(galaxy, carrier).is_empty(), "seen")


func test_a_warship_seen_at_a_gate_is_forgotten_after_20_minutes() -> void:
	var eyes := _raider_sees([_at_sols_gate(&"b5:hyperion", ea, 50_000.0)])
	eyes.detected_ships.clear()
	for minutes: float in [19.0, 2.0]:
		assert_true(CommanderRaid.route_for(galaxy, carrier).is_empty(), "remembered")
		NetworkTime._tick += roundi(minutes * 3600.0)
		ThreatAssessment.observe(carrier, ThreatAssessment.now())
	assert_false(CommanderRaid.route_for(galaxy, carrier).is_empty(), "21 minutes on")


func test_a_warship_seen_far_from_the_gate_does_not_guard_it() -> void:
	_raider_sees([_at_sols_gate(&"b5:hyperion", ea, 201_000.0)])
	assert_false(CommanderRaid.route_for(galaxy, carrier).is_empty())


func test_freighters_fighters_and_friends_guard_no_gate() -> void:
	_raider_sees([_at_sols_gate(&"b5:ea_freighter_medium", ea, 50_000.0), _at_sols_gate(STARFURY, ea, 50_000.0),
			_at_sols_gate(&"b5:raider_carrier", raiders, 50_000.0)])
	assert_false(CommanderRaid.route_for(galaxy, carrier).is_empty())


func test_the_scout_comes_home_when_a_warship_is_seen_at_the_gate() -> void:
	var scout := _think()
	assert_eq(scout.type, Objective.Type.SCOUT)
	_raider_sees([_at_sols_gate(&"b5:hyperion", ea, 50_000.0)])
	_think()
	assert_true(scout.is_closed() or scout.params.has("ended"))


func test_the_sandboxs_raiders_raid() -> void:
	var scenario := load(Content.path_of(&"b5:sandbox")) as Scenario
	for f in scenario.factions:
		if f.name == "Raiders":
			assert_eq(f.doctrine.raid_fighters, 3)
			assert_eq(f.doctrine.raid_every_seconds, 1800.0)
			assert_eq(f.doctrine.first_raid_seconds, 600.0)
	for s in scenario.ships:
		if s.faction == "Raiders":
			assert_eq(s.crew.filter(func(c: ScenarioCrew) -> bool: return c.wing != "").size(), 8)


func test_the_sandboxs_carrier_waits_where_the_ore_arrives() -> void:
	# Io's shuttles take ore to Proxima, a beam of 127 km: only from right beside the raiding
	# place is a raid in time.
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	world.start_new_world()  # The Sandbox, the default.
	var theirs: Ship = null
	for ship in world.zones.hyperspace().get_ships():
		if ship.is_capital and ship.faction.resource_name == "Raiders":
			theirs = ship
	var route := CommanderRaid.route_for(world, theirs)
	assert_eq(route.key, "Proxima Beacon from Sol Beacon")
	# Owner, 2026-12-31: only gates with no station within 200 km. Proxima's is 300 km
	# out, Immolan's 250 km.
	var keys := CommanderRaid.routes_for(world, theirs.faction).map(func(r: Dictionary) -> String: return r.key)
	keys.sort()
	assert_eq(keys, ["Immolan Beacon from Epsilon Eridani Beacon", "Immolan Beacon from Proxima Beacon",
			"Proxima Beacon from Immolan Beacon", "Proxima Beacon from Sol Beacon"])
	var prey := CommanderRaid.seconds_left(route.far - route.out * 6000, -route.out * 800, route)
	assert_gt(prey, CommanderRaid.seconds_to_wait(theirs, route, 3), "in time once a scout sees it come out of Sol's gate")


func test_the_carrier_sees_a_burning_shuttle_at_15_km() -> void:
	var shuttle := _shuttle(60_000.0, 0.0, false)
	var burn: float = Steering.accelerations(shuttle).forward * shuttle.mass
	var chemical: DriveProfile = load("res://ship_systems/drives/chemical.tres")
	shuttle.em_output = shuttle.emissions_for({chemical: burn}).x
	for km: float in [14.0, 16.0]:
		assert_eq(ShipSensors.detects(carrier.sensor, shuttle.global_position + Vector3(0, km * 1000.0, 0), shuttle,
				hyperspace.sensor_medium), km < 15.0, "%s km, output %s" % [km, shuttle.em_output])


# Prey that only passes the beacon (#109) ----------------------------------------

func test_prey_that_flies_on_past_the_beacon_is_let_go_and_the_next_raid_may_go_at_once() -> void:
	var out := _raid_out()
	var raid: Objective = out[0]
	var shuttle: Ship = out[1]
	assert_gt(_clock().next_tick, NetworkTime.tick)
	# Measured 50 km out: one that stops goes at 768 m/s, turning 73 degrees at 786, 25 degrees at 1054.
	shuttle.place(Transform3D(Basis(), SOL + way * 50_000))
	for speed: float in [768.0, 786.0]:
		shuttle.linear_velocity = -way * speed
		assert_eq(RaidDuty.why_over(galaxy, raid), "", "%d m/s" % speed)
	shuttle.linear_velocity = -way * 1054.0
	assert_eq(RaidDuty.why_over(galaxy, raid), RaidDuty.TOO_FAST_ENDS)
	shuttle.health = shuttle.max_health - 10
	assert_eq(RaidDuty.why_over(galaxy, raid), "", "hit, it runs: they are beside it")
	shuttle.health = shuttle.max_health
	RaidDuty.finish(galaxy, raid)
	assert_eq(_clock().next_tick, NetworkTime.tick)


func test_no_raid_on_one_already_too_fast_to_catch() -> void:
	var route := CommanderRaid.route_for(galaxy, carrier)
	var shuttle := _shuttle(110_000.0, 1100.0)
	assert_eq(CommanderRaid.choose_prey(galaxy, carrier, route, 1), shuttle)
	shuttle.linear_velocity = -way * 1370.0
	assert_null(CommanderRaid.choose_prey(galaxy, carrier, route, 1))


func test_a_raid_is_over_when_the_score_with_its_prey_rises() -> void:
	# #122: the prey is picked once, so peace has to end the raid, not only the next one.
	var raid: Objective = _raid_out()[0]
	assert_eq(RaidDuty.why_over(galaxy, raid), "")
	assert_eq(FactionScores.change_to(galaxy, raiders, ea, -29), "")
	assert_eq(RaidDuty.why_over(galaxy, raid), "prey is no enemy now")
	assert_null(Engagement.pick_target(_pilot(raid.claims[0])))
