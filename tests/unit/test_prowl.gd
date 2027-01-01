extends GutTest
## Where a raiding carrier's NPC commander keeps it (CommanderProwl; owner, 2026-12-25): it
## follows the trade from one raiding place to another, and hides at the edge of the beam's
## signal from a stronger force. The helmsman gets it as an order.

const Ticks := preload("res://tests/unit/ticks.gd")
const FIGHTER := &"b5:raider_fighter"
const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const MINUTE := 60 * 60
const SOL := Vector3(10_000, 2000, -5000)
const RAN := SOL + Vector3(180_000, 0, 240_000)
const PROXIMA := SOL + Vector3(0, 0, -127_400)

var galaxy: Galaxy
var hyperspace: System
var raiders: Faction
var ea: Faction
var carrier: Ship
var captain: Character
var helmsman: Character
var to_ran := (RAN - SOL).normalized()
var to_sol := (SOL - PROXIMA).normalized()  # From Proxima.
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
	_system("Sol", SOL)
	_system("Ran", RAN)
	_system("Proxima", PROXIMA)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = _carrier("Carrier", PROXIMA + to_sol * 50_000 + Vector3.UP * 3300)
	captain = _seat(carrier, "Bridge")
	helmsman = _seat(carrier, "Helm")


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


func _carrier(title: String, at: Vector3) -> Ship:
	var c := _ship(&"b5:raider_carrier", raiders, at)
	c.name = title
	for i in 4:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = FIGHTER
		(c.get_component(ShipStorage) as ShipStorage).stored().append(r)
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(c.ship_id, "Raider Wing", id)
		galaxy.state.air_groups.tag(c.spawn_crew(Character.pilot_data("%s pilot %d" % [title, i], raiders.faction_id, 0, id)))
	return c


func _seat(c: Ship, console: String) -> Character:
	var who := c.spawn_crew(Character.pilot_data(console, raiders.faction_id, 3, galaxy.ids.next_pilot()))
	assert_true((c.get_node("Consoles/" + console) as Console).occupy(who))
	return who


func _ship(id: StringName, faction: Faction, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	s.name = "%s %d" % [id.get_slice(":", 1), s.ship_id]
	hyperspace.add_ship(s)
	s.place(Transform3D(Basis(), at))
	s.linear_velocity = velocity
	s.faction_id = faction.faction_id
	return s


## A ship of the Earth Alliance the carrier sees.
func _seen(id: StringName, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var s := _ship(id, ea, at, velocity)
	carrier.detected_ships.append(s)
	return s


func _unsee(s: Ship) -> void:
	carrier.detected_ships.erase(s)
	s.queue_free()


func _think(c := carrier, who := captain) -> Objective:
	assert_eq(who.current_ship, c)
	TreeRunner.of(preload("res://ai/trees/prowl.tres"), who).tick()
	return CommanderProwl.order_of(galaxy, c)


## The commander looks at its raids: the order it posted, or null (as in test_raid.gd).
func _raid() -> Objective:
	var before := galaxy.state.objectives.all()
	TreeRunner.of(preload("res://ai/trees/send_raids.tres"), captain).tick()
	for o in galaxy.state.objectives.all():
		if not o in before:
			return o
	return null


func _wait(minutes: float) -> void:
	NetworkTime._tick += roundi(minutes * MINUTE)


# Following the trade -----------------------------------------------------------

func test_it_waits_beside_the_nearest_raiding_place() -> void:
	var order := _think()
	assert_eq(order.type, Objective.Type.HOLD_STATION)
	assert_eq(order.assignee_id, helmsman.pilot_id, "the helmsman's order")
	assert_eq(order.params.anchor_ship_id, carrier.ship_id)
	assert_almost_eq(order.params.position, carrier.global_position, Vector3.ONE, "it is there already")
	assert_string_contains(order.description, "Proxima Beacon")
	assert_eq(_think(), order, "one standing order")
	assert_true(CommanderProwl.may_launch(galaxy, carrier))


func test_it_stays_where_cargo_ships_come() -> void:
	var order := _think()
	for i in 4:
		_wait(40)  # Gaps of 37 minutes are common in the Sandbox (measured).
		var s := _seen(SHUTTLE, PROXIMA + to_sol * 90_000, -to_sol * 900)
		assert_eq(_think(), order)
		_unsee(s)


func test_with_no_trade_for_45_minutes_it_goes_where_it_saw_some() -> void:
	var first := _think()
	# On its way to Ran, seen by a scout: not where the nearest other place is.
	var s := _seen(SHUTTLE, RAN - to_ran * 90_000, to_ran * 900)
	_think()
	_unsee(s)
	_wait(44)
	assert_eq(_think(), first)
	_wait(2)
	var next := _think()
	assert_ne(next, first)
	assert_true(first.is_closed())
	assert_almost_eq((RAN - to_ran * 50_000).distance_to(next.params.position), 3300.0, 1.0)
	assert_string_contains(next.description, "Ran Beacon")
	assert_false(CommanderProwl.may_launch(galaxy, carrier), "nobody flies out while it is on its way")
	_wait(60)
	assert_eq(_think(), next, "it gets there first, however long that takes")


func test_with_none_seen_anywhere_it_tries_the_places_in_turn() -> void:
	var visited := {}
	for i in CommanderRaid.routes(galaxy).size():
		var order := _think()
		visited[order.params.spot] = true
		carrier.place(Transform3D(Basis(), order.params.position))
		_think()
		_wait(46)
	assert_eq(visited.size(), CommanderRaid.routes(galaxy).size())


func test_two_carriers_wait_at_different_places() -> void:
	var order := _think()
	var second := _carrier("Second", PROXIMA + to_sol * 48_000 + Vector3.UP * 3300)
	var other := _seat(second, "Bridge")
	_seat(second, "Helm")
	var theirs := _think(second, other)
	assert_ne(theirs.params.spot, order.params.spot)


## A hostile station by the gate of [param system] (CommanderRaid.gate_is_guarded).
func _guard(system: String) -> void:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	galaxy.zones.get_system(system).add_station(station)
	station.place(Transform3D(Basis(), Vector3(0, 50_000, 0)))
	station.faction_id = ea.faction_id


func test_it_never_goes_to_a_guarded_gate() -> void:
	_guard("Ran")
	var visited := {}
	for i in 6:
		var order := _think()
		visited[order.params.spot] = true
		carrier.place(Transform3D(Basis(), order.params.position))
		_think()
		_wait(46)
	assert_eq(visited.size(), 3, "of four places, all but Ran's")
	assert_false(visited.has("Ran Beacon from Sol Beacon"))


func test_it_leaves_a_guarded_gate_though_cargo_ships_come() -> void:
	# As one in a save from before did: at Sol, where there are always some.
	var first := _think()
	_guard("Proxima")
	_seen(SHUTTLE, PROXIMA + to_sol * 90_000, -to_sol * 900)
	_think()
	var next := _think()
	assert_ne(next, first)
	assert_ne(next.params.spot, first.params.spot)


func test_with_every_gate_guarded_it_waits_where_it_is() -> void:
	for system in ["Sol", "Ran", "Proxima"]:
		_guard(system)
	var order := _think()
	assert_eq(order.params.position, carrier.global_position)
	assert_eq(_think(), order, "and isn't told so again each second")


func test_it_does_not_leave_a_raid_behind() -> void:
	var order := _think()
	galaxy.state.objectives.post(Objective.Type.RAID, 0, raiders.faction_id, 1, {"anchor_ship_id": carrier.ship_id,
			"since": NetworkTime.tick, "seen": NetworkTime.tick, "sent": 1, "prey_id": 0,
			"system": String(hyperspace.name), "beacon": SOL, "out": to_ran}, "Raid")
	_wait(50)
	assert_eq(_think(), order)


func test_the_scout_is_called_home_when_it_moves() -> void:
	_think()
	CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine)
	var scout := _raid()
	assert_eq(scout.type, Objective.Type.SCOUT)
	_wait(46)
	_think()
	assert_true(scout.is_closed(), "still aboard, so done at once")
	assert_null(_raid(), "none on the way")


# The helmsman ------------------------------------------------------------------

func test_the_helmsman_flies_it() -> void:
	carrier.place(Transform3D(Basis(), PROXIMA + to_sol * 30_000 + Vector3.UP * 3300))
	var order := _think()
	var tree := BehaviorTree.new()
	tree.root_task = preload("res://ai/tasks/crew/keep_off_beacons.gd").new()
	var runner := TreeRunner.of(tree, helmsman)
	runner.tick()
	assert_eq(helmsman.ai_pilot.station(), order.params.position)
	galaxy.state.objectives.set_params(order.id, {"position": order.params.position + Vector3.UP * 300})
	runner.tick()
	assert_eq(helmsman.ai_pilot.station(), order.params.position)


func test_whoever_takes_the_helm_gets_the_order() -> void:
	var first := _think()
	var console := helmsman.current_console
	helmsman.free()
	var other := carrier.spawn_crew(Character.pilot_data("Other", raiders.faction_id, 3, galaxy.ids.next_pilot()))
	assert_true(console.occupy(other))
	var order := _think()
	assert_true(first.is_closed())
	assert_eq(order.assignee_id, other.pilot_id)
	assert_eq(order.params, first.params)


func test_only_raiding_carriers_in_hyperspace_prowl() -> void:
	raiders.doctrine.raid_fighters = 0
	assert_null(_think())


# Hiding ------------------------------------------------------------------------

func _off_the_beam(order: Objective) -> float:
	return hyperspace.beams.distance_from(order.params.position)


func test_it_hides_from_a_warship_at_the_edge_of_the_signal() -> void:
	_think()
	var scout := _raid()
	var warship := _seen(&"b5:hyperion", carrier.global_position + to_sol * 40_000)
	var order := _think()
	assert_true(order.params.hiding)
	var off := _off_the_beam(order)
	assert_gt(off, 3500.0, "out of sight of ships on the beam")
	assert_gt(TachyonBeams.strength_at(off, carrier.sensor.tachyon_sensitive), 0.0, "its own sensor still reads the beam")
	assert_eq(TachyonBeams.strength_at(off, 1.0), 0.0, "no other's does")
	assert_true(scout.is_closed(), "nobody out to lead them to it")
	assert_false(CommanderProwl.may_launch(galaxy, carrier))
	assert_null(_raid())
	_unsee(warship)
	_wait(9)
	assert_true(_think().params.hiding)
	_wait(2)
	order = _think()
	assert_false(order.params.hiding, "nothing strong seen for 10 minutes")
	assert_almost_eq(_off_the_beam(order), 3300.0, 1.0, "back to its place")


func test_it_hides_from_more_fighters_than_it_has_ready() -> void:
	_think()
	for i in 4:
		_seen(STARFURY, carrier.global_position + Vector3(5000, 200 * i, 0))
	assert_false(_think().params.hiding, "four against its four")
	var far := _seen(STARFURY, carrier.global_position + to_sol * 51_000)
	assert_false(_think().params.hiding, "the fifth is too far off to matter")
	far.place(Transform3D(Basis(), carrier.global_position + to_sol * 49_000))
	assert_true(_think().params.hiding)


func test_its_own_raiders_out_flying_count_as_ready() -> void:
	_think()
	var scout := _raid()
	assert_eq(scout.claims.size(), 1)
	for i in 4:
		_seen(STARFURY, carrier.global_position + Vector3(5000, 200 * i, 0))
	assert_false(_think().params.hiding)


func test_unarmed_ships_and_its_own_side_are_no_threat() -> void:
	_think()
	for i in 4:
		_seen(SHUTTLE, carrier.global_position + Vector3(5000, 200 * i, 0))
		carrier.detected_ships.append(_ship(FIGHTER, raiders, carrier.global_position + Vector3(-5000, 200 * i, 0)))
	assert_false(_think().params.hiding)


func test_a_warship_on_its_beam_counts_however_far() -> void:
	_think()
	_seen(&"b5:hyperion", RAN - to_ran * 100_000)
	assert_false(_think().params.hiding, "one on another beam")
	_seen(&"b5:hyperion", PROXIMA + to_sol * 115_000)
	assert_true(_think().params.hiding, "its scout sees this one come")


func test_raiders_coming_in_to_dock_count_as_its_own() -> void:
	_think()
	for pilot in CommanderRaid.free_pilots(galaxy, carrier).slice(0, 3):
		galaxy.state.objectives.assign(Objective.Type.DOCK, 0, pilot.pilot_id, raiders.faction_id,
				{"carrier_id": carrier.ship_id, "system": String(hyperspace.name)}, "Dock")
	for i in 2:
		_seen(STARFURY, carrier.global_position + Vector3(5000, 200 * i, 0))
	assert_false(_think().params.hiding)


# Over time ---------------------------------------------------------------------

func test_after_a_restart_it_still_knows_cargo_came() -> void:
	var order := _think()
	_wait(60)
	raiders.cargo_seen.clear()
	var s := _seen(SHUTTLE, PROXIMA + to_sol * 90_000, -to_sol * 900)
	_think()
	_unsee(s)
	raiders.cargo_seen.clear()  # Not in the save, as the order is.
	_wait(2)
	assert_eq(_think(), order)


func test_the_order_goes_with_the_carrier() -> void:
	var order := _think()
	CommanderProwl.lost(galaxy, carrier)
	assert_true(order.is_closed())


func test_with_every_place_taken_it_stays_where_it_is() -> void:
	var order := _think()
	for route in CommanderRaid.routes(galaxy):
		if route.key != order.params.spot:
			var other := _ship(&"b5:raider_carrier", raiders, route.on_beam + Vector3.UP * 3300)
			galaxy.state.objectives.assign(Objective.Type.HOLD_STATION, 0, 0, raiders.faction_id, {"anchor_ship_id":
					other.ship_id, "system": String(hyperspace.name), "position": other.global_position, "spot": route.key,
					"quiet_since": 1, "hiding": false, "alarm": 0}, "")
	var extra := _carrier("Extra", PROXIMA + to_sol * 60_000 + Vector3.UP * 3300)
	_seat(extra, "Helm")
	var other := _seat(extra, "Bridge")
	var theirs := _think(extra, other)
	assert_eq(theirs.params.position, extra.global_position)
	assert_eq(theirs.params.spot, "")
	_wait(46)
	assert_eq(_think(extra, other).params.position, extra.global_position, "still none free")


# Flown -------------------------------------------------------------------------

func _fly(seconds: float) -> void:
	var from := NetworkTime._tick
	await Ticks.run(int(seconds * 60.0), from, 6)
	NetworkTime._tick = from + int(seconds * 60.0)


func test_flown_it_gets_to_its_place_and_out_to_the_edge() -> void:
	carrier.place(Transform3D(Basis(), PROXIMA + to_sol * 44_000 + Vector3.UP * 3300))
	await _fly(3.0)
	var order := CommanderProwl.order_of(galaxy, carrier)
	assert_not_null(order, "its commander's own tree gave it")
	assert_false(CommanderProwl.may_launch(galaxy, carrier))
	await _fly(150.0)
	assert_true(CommanderProwl.may_launch(galaxy, carrier))
	gut.p("%.0f m from its place, %.1f m/s" % [carrier.global_position.distance_to(order.params.position), carrier.linear_velocity.length()])
	var warship := _ship(&"b5:hyperion", ea, carrier.global_position + Vector3(0, 9000, 0))
	carrier.detected_ships.append(warship)
	_think()
	warship.queue_free()
	await _fly(120.0)
	var off := hyperspace.beams.distance_from(carrier.global_position)
	gut.p("%.0f m off the beam" % off)
	assert_between(off, TachyonBeams.REACH_M + 300.0, TachyonBeams.REACH_M * sqrt(carrier.sensor.tachyon_sensitive),
			"out of others' reach, in its own")
