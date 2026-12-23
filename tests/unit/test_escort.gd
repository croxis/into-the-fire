extends GutTest
## Escorts, step 1 (#67; owner, 2026-12-23): fighters of a station's air group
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
	var left := AiPilot.formation_offset(0, 20.0)
	var right := AiPilot.formation_offset(1, 20.0)
	assert_lt(left.x * right.x, 0.0, "one each side")
	assert_gt(left.z, 0.0, "behind: the nose is -Z")
	assert_almost_eq(left.length(), 220.0, 1.0, "200 m off, and the ships' own size")
	assert_gt(AiPilot.formation_offset(0, 300.0).length(), 480.0, "further from a big ship")
	assert_gt(AiPilot.formation_offset(2, 20.0).distance_to(left), 150.0, "a third has a place of its own")


func test_the_way_to_its_place_goes_round_the_charge() -> void:
	var place := Vector3(200, 0, 50)
	assert_eq(AiPilot.way_past(Vector3(900, 0, 0), place, 120.0), place, "nothing in between")
	var corner := AiPilot.way_past(Vector3(-900, 10, 0), place, 120.0)
	assert_ne(corner, place, "the charge is in between")
	assert_gt(corner.length(), 120.0)
	assert_eq(AiPilot.way_past(corner, place, 120.0), place, "from there it is clear")
	assert_gt(AiPilot.way_past(Vector3(-900, 0, 0), Vector3(900, 0, 0), 120.0).length(), 120.0, "dead ahead")


func test_an_escort_whose_charge_is_gone_stops() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var pilot := _flying(FIGHTER, Vector3(20300, 0, 0), "A")
	pilot.ai_pilot.escort(lead.current_ship, 0)
	pilot.current_ship.linear_velocity = Vector3(0, 0, -100)
	lead.current_ship.queue_free()
	await _fly(20.0)
	assert_null(pilot.ai_pilot.escorting())
	assert_lt(pilot.current_ship.linear_velocity.length(), 5.0)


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
