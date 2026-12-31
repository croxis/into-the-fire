extends GutTest
## Escorts, steps 1 and 2 (#67, #68; owner, 2026-12-23): fighters of a station's air group
## launch, keep their places either side of a moving ship (the charge), wait outside
## while it is at a station, and go home once it is home or lost (EscortDuty, the
## escort tree, AiPilot.escort). All in one system. Long flights: test_escort_flight.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
const TreeRunner := preload("res://tests/unit/tree_runner.gd")
const FIGHTER := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const FAST := 10

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO)
	other = _station("Other", Vector3(0, 0, -9000))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(title: String, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	return s


func _stock(station: Ship, id: StringName, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = id
		_hangar(station).stored().append(r)


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


## A pilot of [param station]'s air group aboard it.
func _crew(station: Ship, who: String) -> Character:
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(station.ship_id, "Wing", id)
	var c := station.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(c)
	return c


## An NPC of Home's air group at the helm of a new ship out at [param at].
func _flying(id: StringName, at: Vector3, who := "Pilot") -> Character:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = who + "'s ship"
	ship.faction_id = ea.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	var pilot_id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Wing", pilot_id)
	var pilot := ship.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, pilot_id))
	galaxy.state.air_groups.tag(pilot)
	ShipLaunch.helm_console(ship).occupy(pilot)
	return pilot


## A hostile fighter at [param at], known to Home's side ([param seen_by]'s sensors).
func _hostile(at: Vector3, seen_by: Character) -> Ship:
	var raiders := galaxy.factions.find_by_name("Raiders")
	if raiders == null:
		raiders = galaxy.factions.create("Raiders")
		galaxy.factions.set_score(raiders, ea, -30)
	var ship: Ship = Content.instantiate(FIGHTER)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = "Hostile"
	ship.faction_id = raiders.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	seen_by.current_ship.detected_ships.append(ship)
	return ship


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


## An escort of two for [param charge], claimed by two pilots flying near it.
func _escort_of(charge: Ship) -> Objective:
	var a := _flying(FIGHTER, charge.global_position + Vector3(1000, 0, 0), "A")
	var b := _flying(FIGHTER, charge.global_position + Vector3(-1000, 0, 0), "B")
	var order := EscortDuty.post(galaxy, 0, home, charge, [a, b] as Array[Character])
	assert_not_null(order)
	return order


## Runs [param seconds] of game time, [param each] (if any) every third of a second.
func _fly(seconds: float, each := Callable()) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, FAST)
		_tick += 20
		if each.is_valid():
			each.call()


# Places ------------------------------------------------------------------------

func test_places_are_either_side_and_slightly_behind() -> void:
	var left := Formation.offset(0, 20.0)
	var right := Formation.offset(1, 20.0)
	assert_lt(left.x * right.x, 0.0, "one each side")
	assert_gt(left.z, 0.0, "behind: the nose is -Z")
	assert_almost_eq(left.length(), 220.0, 1.0, "200 m off, and the ships' own size")
	assert_gt(Formation.offset(0, 300.0).length(), 480.0, "further from a big ship")
	assert_gt(Formation.offset(2, 20.0).distance_to(left), 150.0, "a third has a place of its own")


func test_the_way_to_its_place_goes_round_the_charge() -> void:
	var place := Vector3(200, 0, 50)
	assert_eq(Formation.way_past(Vector3(900, 0, 0), place, 120.0), place, "nothing in between")
	var corner := Formation.way_past(Vector3(-900, 10, 0), place, 120.0)
	assert_ne(corner, place, "the charge is in between")
	assert_gt(corner.length(), 120.0)
	assert_eq(Formation.way_past(corner, place, 120.0), place, "from there it is clear")
	assert_gt(Formation.way_past(Vector3(-900, 0, 0), Vector3(900, 0, 0), 120.0).length(), 120.0, "dead ahead")


func test_an_escort_whose_charge_is_gone_stops() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var pilot := _flying(FIGHTER, Vector3(20300, 0, 0), "A")
	pilot.ai_pilot.escort(lead.current_ship, 0)
	pilot.current_ship.linear_velocity = Vector3(0, 0, -100)
	lead.current_ship.queue_free()
	await _fly(20.0)
	assert_null(pilot.ai_pilot.escorting())
	assert_lt(pilot.current_ship.linear_velocity.length(), 5.0)


## A fighter near its place beside a shuttle that speeds up for 10 s, then brakes. It turned its nose
## after every small correction, spun for many seconds and slid past close to its charge
## (2026-12-26): its side and reverse jets are enough here.
func test_an_escort_keeps_its_nose_steady_while_its_charge_speeds_up_and_brakes() -> void:
	for start: Vector3 in [Vector3(221, 0, 55), Vector3(420, 60, 55)]:
		var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
		var charge := lead.current_ship
		charge.linear_velocity = Vector3(0, 0, -150)
		lead.ai_pilot.fly_to(Vector3(20000, 0, -60000))
		var pilot := _flying(FIGHTER, charge.global_position + start, "A")
		var fighter := pilot.current_ship
		fighter.linear_velocity = charge.linear_velocity
		pilot.ai_pilot.escort(charge, 0)
		var seen := {"turned": 0.0, "nearest": INF, "slowest": INF, "fastest": 0.0}
		var look := func() -> void:
			seen.turned += fighter.local_angular_velocity.length() * 20.0 / 60.0
			seen.nearest = minf(seen.nearest, fighter.global_position.distance_to(charge.global_position))
			seen.fastest = maxf(seen.fastest, charge.linear_velocity.length())
			seen.slowest = minf(seen.slowest, charge.linear_velocity.length())
		await _fly(10.0, look)
		lead.ai_pilot.fly_to(Vector3(20000, 0, -4500))
		await _fly(30.0, look)
		gut.p("from %s: turned %.1f rad, nearest %.0f m, charge %.0f to %.0f m/s" % [start, seen.turned, seen.nearest, seen.slowest, seen.fastest])
		assert_gt(seen.fastest, 230.0, "it sped up")
		assert_lt(seen.slowest, 120.0, "and braked")
		assert_lt(seen.turned, 4.0, "turned to its place and back at most")
		assert_gt(seen.nearest, 180.0, "never close to its charge")
		assert_lt(fighter.global_position.distance_to(pilot.ai_pilot.formation_place(fighter)), 60.0, "in its place")
		charge.queue_free()
		fighter.queue_free()


# The order ---------------------------------------------------------------------

func test_the_order_is_filled_at_once() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	assert_eq(order.type, Objective.Type.ESCORT)
	assert_eq(order.claims.size(), 2)
	assert_eq(order.state, Objective.State.FILLED, "nobody else is drawn out")
	assert_has(ObjectiveBoard.AIR_GROUP_TYPES, Objective.Type.ESCORT)
	assert_false(EscortDuty.is_over(galaxy, order))
	assert_null(EscortDuty.post(galaxy, 0, home, lead.current_ship, [] as Array[Character]), "nobody to send")


func test_free_pilots_come_before_those_on_patrol() -> void:
	_stock(home, FIGHTER, 1)
	var patrol := galaxy.state.objectives.post(Objective.Type.PATROL, 0, ea.faction_id, 2,
			{"anchor_ship_id": home.ship_id, "system": "Here", "route": [Vector3(3000, 0, 0)]}, "Patrol")
	var out := _flying(FIGHTER, Vector3(3000, 0, 0), "Out")
	galaxy.state.objectives.claim(patrol.id, out.pilot_id, ea, galaxy.factions, home.ship_id)
	galaxy.state.objectives.set_slots(patrol.id, 1)
	var idle := _crew(home, "Idle")
	assert_eq(EscortDuty.pilots_for(galaxy, home, 2, false), [idle] as Array[Character], "the patrol keeps its own")
	assert_eq(EscortDuty.pilots_for(galaxy, home, 2, true), [idle, out] as Array[Character], "unless told to take them")
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := EscortDuty.post(galaxy, 0, home, lead.current_ship, [idle, out] as Array[Character])
	assert_eq(order.claims.size(), 2)
	assert_does_not_have(patrol.claims, out.pilot_id, "off the patrol")
	assert_eq(CrewOrders.launch_for_orders(idle, galaxy), "", "it launches for it")
	assert_false(_who(idle.pilot_id).current_ship.is_station)


func test_the_escort_waits_while_its_charge_is_docked_elsewhere() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge := lead.current_ship
	var order := _escort_of(charge)
	assert_null(EscortDuty.waits_at(galaxy, order), "out in space")
	assert_true(DockingPolicy.bring_aboard(other, charge))
	assert_false(EscortDuty.is_over(galaxy, order))
	assert_eq(EscortDuty.waits_at(galaxy, order), other)


func test_the_escort_is_done_when_its_charge_is_home() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge := lead.current_ship
	var order := _escort_of(charge)
	var pilots := order.claims.duplicate()
	assert_true(DockingPolicy.bring_aboard(home, charge))
	assert_true(EscortDuty.is_over(galaxy, order))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.COMPLETED)
	for id: int in pilots:
		assert_true(galaxy.state.objectives.assigned_to(id).any(func(o: Objective) -> bool:
				return o.type == Objective.Type.DOCK and o.params.carrier_id == home.ship_id), "sent home")


func test_near_a_station_the_escort_waits_outside() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	lead.current_ship.place(Transform3D(Basis(), other.global_position + Vector3(0, 0, 1500)))
	assert_eq(EscortDuty.waits_at(galaxy, order), other)
	other.is_station = false
	other.is_capital = true
	assert_null(EscortDuty.waits_at(galaxy, order), "a carrier it only passes")


func test_a_lost_home_ends_the_escort() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var id := order.claims[0]
	home.queue_free()
	assert_true(EscortDuty.is_over(galaxy, order))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.CANCELLED)
	var given := galaxy.state.objectives.assigned_to(id)
	assert_eq(given.size(), 1)
	assert_eq(given[0].params.get("carrier_id"), other.ship_id, "to the station that is left")


func test_an_escort_waiting_to_launch_stays_when_it_is_over() -> void:
	_stock(home, FIGHTER, 1)
	var idle := _crew(home, "Idle")
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := EscortDuty.post(galaxy, 0, home, lead.current_ship, [idle] as Array[Character])
	assert_true(home.deck.queue_launch(idle))
	assert_false(home.deck.queue_launch(idle), "waiting already")
	lead.current_ship.queue_free()
	EscortDuty.finish(galaxy, order)
	assert_true(home.deck.queue_launch(idle), "it was no longer waiting")


func test_a_lost_charge_ends_the_escort() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	lead.current_ship.queue_free()
	assert_true(EscortDuty.is_over(galaxy, order))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.CANCELLED)


func test_nobody_replaces_an_escort_that_drops_out() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var first := order.claims[0]
	_who(first).current_ship.destroy()
	assert_eq(order.claims.size(), 1, "shot down: off the escort, wherever its pilot respawns")
	assert_eq(order.slots, 1)
	assert_eq(order.state, Objective.State.FILLED)
	assert_eq(EscortDuty.place_of(order, order.claims[0]), 1, "the other stays on its side")
	EscortDuty.drop(galaxy, order, order.claims[0])
	assert_eq(order.state, Objective.State.CANCELLED, "nobody left")


func test_an_order_ended_before_the_launch_keeps_its_pilot_aboard() -> void:
	_stock(home, FIGHTER, 1)
	var idle := _crew(home, "Idle")
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := EscortDuty.post(galaxy, 0, home, lead.current_ship, [idle] as Array[Character])
	lead.current_ship.queue_free()
	assert_ne(CrewOrders.launch_for_orders(idle, galaxy), "")
	assert_eq(idle.current_ship, home)
	assert_true(order.is_closed())
	assert_true(galaxy.state.objectives.assigned_to(idle.pilot_id).is_empty(), "no order home left waiting")


# The tree ----------------------------------------------------------------------

func test_the_tree_escorts_waits_and_goes_home() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge := lead.current_ship
	var order := _escort_of(charge)
	var pilot := _who(order.claims[0])
	var tree := TreeRunner.of(load("res://ai/trees/fly_orders.tres"), pilot)
	tree.tick()
	assert_eq(pilot.ai_pilot.escorting(), charge)
	assert_true(DockingPolicy.bring_aboard(other, charge))
	NetworkTime._tick += 60
	tree.tick()
	assert_null(pilot.ai_pilot.escorting())
	assert_true(pilot.ai_pilot.has_orders(), "holding off the station")
	assert_lt(pilot.ai_pilot.current_target().distance_to(other.global_position), 5000.0)
	var record: ObjectRecord = _hangar(other).stored()[0]
	_hangar(other).take(record)
	_hangar(home).put(record)
	NetworkTime._tick += 60
	tree.tick()
	assert_eq(EscortDuty.held_by(pilot, galaxy), null)
	assert_eq(order.state, Objective.State.COMPLETED)


func test_a_badly_damaged_escort_goes_home_alone() -> void:
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.retreat_when_hull_percent = 0.25
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var pilot := _who(order.claims[0])
	pilot.current_ship.health = 1
	TreeRunner.of(load("res://ai/trees/fly_orders.tres"), pilot).tick()
	assert_eq(order.claims.size(), 1)
	assert_eq(order.slots, 1, "nobody takes its place")
	assert_false(order.is_closed())
	assert_false(galaxy.state.objectives.assigned_to(pilot.pilot_id).is_empty(), "ordered home")


# Fighting near the charge (#68) ------------------------------------------------

func _with_doctrine() -> void:
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.intercept_range = 20000.0


func test_an_escort_fights_only_near_its_charge() -> void:
	_with_doctrine()
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var pilot := _who(order.claims[0])  # 1 km along +x from the charge.
	var hostile := _hostile(Vector3(25900, 0, 0), pilot)
	assert_null(Engagement.pick_target(pilot), "4.9 km from the pilot, 5.9 km from the charge")
	hostile.place(Transform3D(Basis(), Vector3(24500, 0, 0)))
	assert_eq(Engagement.pick_target(pilot), hostile, "4.5 km from the charge")
	hostile.place(Transform3D(Basis(), Vector3(25900, 0, 0)))
	assert_null(Engagement.pick_target(pilot, hostile), "it doesn't chase it further")
	EscortDuty.drop(galaxy, order, order.claims[1])
	galaxy.state.objectives.release_all(pilot.pilot_id)
	assert_eq(Engagement.pick_target(pilot), hostile, "no longer an escort: doctrine alone")


## Another side's ship under escort: hit by a neutral, its escort fights back for it; hit by a stray
## shot of the escort's own side, it doesn't turn on them (#121).
func test_an_escort_fights_back_for_its_charge_but_never_at_its_own_side() -> void:
	_with_doctrine()
	var charge := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead").current_ship
	var pilot := _who(_escort_of(charge).claims[0])
	charge.faction_id = galaxy.factions.create("Narn").faction_id
	var friend := _flying(FIGHTER, Vector3(21500, 0, 0), "Friend").current_ship
	pilot.current_ship.detected_ships.append(friend)
	assert_has(Engagement.seen_by_side(pilot, galaxy), friend, "seen, so only its side spares it")
	_hit(charge, friend)
	assert_null(Engagement.pick_target(pilot), "a stray shot of its own side")
	var neutral := _hostile(Vector3(22000, 0, 0), pilot)
	galaxy.factions.clear_scores()
	assert_null(Engagement.pick_target(pilot), "neutral")
	_hit(charge, neutral)
	assert_eq(Engagement.pick_target(pilot), neutral, "it hit the charge")


func _hit(target: Ship, by: Ship) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, by)
	shot.side = by.faction
	target.take_shot(1.0, shot)


func test_a_waiting_escort_fights_near_the_station_its_charge_is_in() -> void:
	_with_doctrine()
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var pilot := _who(order.claims[0])
	assert_true(DockingPolicy.bring_aboard(other, lead.current_ship))
	pilot.current_ship.place(Transform3D(Basis(), other.global_position + Vector3(3000, 0, 0)))
	var hostile := _hostile(other.global_position + Vector3(4000, 0, 0), pilot)
	assert_eq(Engagement.pick_target(pilot), hostile)
	hostile.place(Transform3D(Basis(), other.global_position + Vector3(7000, 0, 0)))
	assert_null(Engagement.pick_target(pilot))


func test_with_the_charge_destroyed_they_fight_on_then_go_home() -> void:
	_with_doctrine()
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge_id := lead.current_ship.ship_id
	var order := _escort_of(lead.current_ship)
	var a := _who(order.claims[0])
	var b := _who(order.claims[1])
	var hostile := _hostile(Vector3(23000, 0, 0), a)
	b.current_ship.health = 1  # Too damaged to fight.
	ea.doctrine.retreat_when_hull_percent = 0.25
	lead.current_ship.destroy()
	EscortDuty.finish(galaxy, order)
	assert_eq(order.claims, [a.pilot_id] as Array[int], "the one with a hostile to fight stays out")
	assert_eq(order.slots, 1)
	assert_false(order.is_closed())
	assert_false(galaxy.state.objectives.assigned_to(b.pilot_id).is_empty(), "the other goes home")
	assert_true(EscortDuty.is_over(galaxy, order), "over all the same")
	assert_null(EscortDuty.order_for(galaxy, charge_id), "the ship could be given a new escort")
	hostile.queue_free()
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.CANCELLED)
	assert_false(galaxy.state.objectives.assigned_to(a.pilot_id).is_empty(), "then home too")


func test_a_fight_when_the_charge_gets_home_is_finished_first() -> void:
	_with_doctrine()
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var a := _who(order.claims[0])
	var hostile := _hostile(Vector3(23000, 0, 0), a)
	assert_true(DockingPolicy.bring_aboard(home, lead.current_ship))
	EscortDuty.finish(galaxy, order)
	assert_has(order.claims, a.pilot_id)
	hostile.queue_free()
	var record: ObjectRecord = _hangar(home).stored().back()
	_hangar(home).take(record)  # Off again, on a run of its own.
	assert_true(EscortDuty.is_over(galaxy, order), "it doesn't start again")
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.COMPLETED, "the charge did get home")


func test_the_last_one_shot_down_after_the_charge_got_home_still_completes_it() -> void:
	_with_doctrine()
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var order := _escort_of(lead.current_ship)
	var a := _who(order.claims[0])
	_hostile(Vector3(23000, 0, 0), a)
	EscortDuty.drop(galaxy, order, order.claims[1])
	assert_true(DockingPolicy.bring_aboard(home, lead.current_ship))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.claims.size(), 1, "still fighting")
	EscortDuty.lost(galaxy, a.pilot_id)
	assert_eq(order.state, Objective.State.COMPLETED)


# The charge waits (#68) --------------------------------------------------------

func test_a_shuttle_leaving_home_waits_for_its_escorts() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge := lead.current_ship
	assert_false(EscortDuty.charge_waits(galaxy, charge), "it has no escort")
	var order := _escort_of(charge)
	assert_false(EscortDuty.charge_waits(galaxy, charge), "too far from home: they catch up")
	var out := BayApproach.to(home, Vector3.ZERO)[0]
	out += (out - home.global_position).normalized() * 4000.0
	charge.place(Transform3D(Basis(), out))
	assert_eq(EscortDuty.waits_at(galaxy, order), null, "clear of home")
	assert_true(EscortDuty.charge_waits(galaxy, charge), "they are far off")
	for id: int in order.claims:
		_who(id).current_ship.place(Transform3D(Basis(), out + Vector3(300, 300 * id, 0)))
	assert_false(EscortDuty.charge_waits(galaxy, charge), "both beside it")
	charge.place(Transform3D(Basis(), BayApproach.to(home, Vector3.ZERO)[0]))
	assert_false(EscortDuty.charge_waits(galaxy, charge), "not in the way of the bay")


## A runner for WaitForEscorts, for a shuttle on a run [param from] to [param to], 4 km
## out from Home, whose one escort is far off.
func _waiting_run(from: Ship, to: Ship) -> TreeRunner:
	var lead := _flying(SHUTTLE, Vector3.ZERO, "Lead")
	var charge := lead.current_ship
	var out := BayApproach.to(home, Vector3.ZERO)[0]
	out += (out - home.global_position).normalized() * 4000.0
	charge.place(Transform3D(Basis(), out))
	var run := galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, lead.pilot_id, ea.faction_id, {
		"anchor_ship_id": home.ship_id, "system": "Here", "from_id": from.ship_id, "to_id": to.ship_id,
		"good": WATER, "units": 1, "step": CargoRun.Step.SELL, "craft_id": charge.ship_id, "craft_type": String(SHUTTLE),
		"sold": 0, "spent": 0, "earned": 0}, "Run")
	galaxy.state.objectives.claim(run.id, lead.pilot_id, ea, galaxy.factions, 0)
	var a := _flying(FIGHTER, out + Vector3(15000, 0, 0), "A")
	assert_not_null(EscortDuty.post(galaxy, 0, home, charge, [a] as Array[Character]))
	var tree := BehaviorTree.new()
	tree.root_task = preload("res://ai/tasks/cargo/wait_for_escorts.gd").new()
	NetworkTime._tick = 100
	return TreeRunner.of(tree, lead)


func test_the_wait_is_a_minute_at_most() -> void:
	var runner := _waiting_run(home, other)
	assert_eq(runner.tick(), BT.RUNNING)
	NetworkTime._tick += EscortDuty.CHARGE_WAIT_TICKS - 40
	assert_eq(runner.tick(), BT.RUNNING)
	NetworkTime._tick += 80
	assert_eq(runner.tick(), BT.FAILURE, "on its way without them")
	NetworkTime._tick += 80
	assert_eq(runner.tick(), BT.FAILURE, "and it doesn't stop again")


func test_a_shuttle_bringing_goods_home_does_not_wait() -> void:
	assert_eq(_waiting_run(other, home).tick(), BT.FAILURE)


# The host command --------------------------------------------------------------

func test_the_host_command_sends_an_escort() -> void:
	_stock(home, FIGHTER, 2)
	_crew(home, "One")
	_crew(home, "Two")
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var commands := EscortCommands.new(galaxy)
	assert_false(commands.npc_escort("Nobody"))
	assert_true(commands.npc_escort("Lead"), "by the pilot's name, from its own station")
	var orders := galaxy.state.objectives.all().filter(func(o: Objective) -> bool: return o.type == Objective.Type.ESCORT)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].params.charge_id, lead.current_ship.ship_id)
	assert_eq(orders[0].claims.size(), 2)
	assert_false(commands.npc_escort("Lead"), "it has one")


func test_the_host_command_takes_the_name_as_the_hud_shows_it() -> void:
	_stock(home, FIGHTER, 2)
	_crew(home, "One")
	_crew(home, "Two")
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	lead.faction.ranks = PackedStringArray(["Ensign"])
	lead.faction.rank_titles = PackedStringArray(["Ens"])
	assert_true(EscortCommands.new(galaxy).npc_escort("Ens Lead"))
