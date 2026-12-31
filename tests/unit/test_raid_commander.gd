extends GutTest
## A raiding carrier's commander, its whole command tree run (ai/roles/command.tres): what
## it decides in one thought, and in which order. First where the carrier waits
## (test_prowl.gd has each rule), then scouts and raids (test_raid.gd).

const FIGHTER := &"b5:raider_fighter"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const MINUTE := 60 * 60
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
	_system("Sol", SOL)
	_system("Ran", RAN)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = _carrier("Carrier", 50_000.0)
	captain = _seat(carrier, "Bridge")
	_seat(carrier, "Helm")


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


## A Raider carrier beside the beam [param out] metres from Sol's beacon, with four pilots
## and fighters.
func _carrier(title: String, out: float) -> Ship:
	var c := _ship(&"b5:raider_carrier", raiders, SOL + way * out + Vector3.UP * 3300.0)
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


## A ship of the Earth Alliance the Raiders see.
func _seen(id: StringName, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var s := _ship(id, ea, at, velocity)
	carrier.detected_ships.append(s)
	return s


func _unsee(s: Ship) -> void:
	carrier.detected_ships.erase(s)
	s.queue_free()


## One thought of [param who]: a tick of a fresh command tree, up to its wait.
func _think(who := captain) -> void:
	var tree: BehaviorTree = load("res://ai/roles/command.tres")
	assert_eq(TreeRunner.of(tree, who).tick(), BT.RUNNING, "it goes on to wait a second, whatever it decided")


func _wait(minutes: float) -> void:
	NetworkTime._tick += roundi(minutes * MINUTE)


func _post(c := carrier) -> Objective:
	return CommanderProwl.order_of(galaxy, c)


func _open(type: Objective.Type) -> Objective:
	return CommanderRaid.order_of(galaxy, raiders, type)


func test_in_one_thought_it_gives_the_helm_its_order_and_sends_a_scout() -> void:
	_think()
	assert_not_null(_post())
	assert_not_null(_open(Objective.Type.SCOUT))


func test_nobody_leaves_in_the_thought_that_sends_it_elsewhere() -> void:
	carrier.place(Transform3D(Basis(), carrier.global_position + way * 20_000))
	_think()
	assert_not_null(_post())
	assert_null(_open(Objective.Type.SCOUT))
	assert_true(galaxy.state.arrivals.has("Raids: Raiders"), "a new world's first raid is timed from now all the same")


func test_moving_on_calls_the_scout_home_and_sends_no_other() -> void:
	_think()
	var scout := _open(Objective.Type.SCOUT)
	var first := _post()
	_wait(46)
	_think()
	assert_true(first.is_closed())
	assert_true(scout.is_closed())
	assert_null(_open(Objective.Type.SCOUT))


func test_hiding_calls_the_scout_home_and_sends_no_other() -> void:
	_think()
	_seen(&"b5:hyperion", carrier.global_position + way * 30_000)
	_think()
	assert_true(_post().params.hiding)
	assert_null(_open(Objective.Type.SCOUT))


func test_it_hides_until_ten_minutes_after_the_threat_was_last_seen() -> void:
	_think()
	var warship := _seen(&"b5:hyperion", carrier.global_position + way * 30_000)
	_think()
	var order := _post()
	_wait(9)
	_think()
	assert_eq(_post(), order, "one order, however long it is seen")
	_unsee(warship)
	_wait(9)
	_think()
	assert_true(_post().params.hiding, "18 minutes from the first sight, 9 from the last")
	_wait(2)
	_think()
	assert_false(_post().params.hiding)


func test_the_quiet_time_counts_from_when_it_arrives() -> void:
	carrier.place(Transform3D(Basis(), carrier.global_position + way * 20_000))
	_think()
	var order := _post()
	_wait(60)
	carrier.place(Transform3D(Basis(), order.params.position))
	_think()
	assert_eq(int(order.params.quiet_since), NetworkTime.tick)
	_wait(44)
	_think()
	assert_eq(_post(), order)
	_wait(2)
	_think()
	assert_ne(_post(), order)


func test_with_nobody_at_the_helm_it_raids_all_the_same() -> void:
	(carrier.get_node("Consoles/Helm") as Console).vacate()
	_think()
	assert_null(_post())
	assert_not_null(_open(Objective.Type.SCOUT))


func test_a_side_that_does_not_raid_does_neither() -> void:
	raiders.doctrine.raid_fighters = 0
	_think()
	assert_null(_post())
	assert_null(_open(Objective.Type.SCOUT))
	assert_false(galaxy.state.arrivals.has("Raids: Raiders"))


func test_a_due_raid_with_no_prey_still_sends_the_scout() -> void:
	CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine).next_tick = 0
	_think()
	assert_null(_open(Objective.Type.RAID))
	assert_not_null(_open(Objective.Type.SCOUT))


func test_a_raid_is_timed_and_counted_as_it_is_sent() -> void:
	var clock := CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine)
	clock.next_tick = 0
	_seen(SHUTTLE, SOL + way * 220_000, -way * 1200)
	_think()
	assert_not_null(_open(Objective.Type.RAID))
	assert_eq(clock.next_tick, NetworkTime.tick + 30 * MINUTE)
	assert_eq(clock.made, 1)


## A raid by [param c] at a shuttle, posted without its commander.
func _raid_of(c: Ship) -> Objective:
	return galaxy.state.objectives.post(Objective.Type.RAID, 0, raiders.faction_id, 1, {"anchor_ship_id": c.ship_id,
			"since": NetworkTime.tick - RaidDuty.LONGEST_TICKS - 1, "seen": NetworkTime.tick, "sent": 1, "prey_id": 0,
			"system": String(hyperspace.name), "beacon": SOL, "out": way}, "Raid")


func test_only_its_own_commander_ends_a_raid() -> void:
	var second := _carrier("Second", 52_000.0)
	var other := _seat(second, "Bridge")
	var raid := _raid_of(carrier)
	_think(other)
	assert_false(raid.params.has("ended"))
	_think()
	assert_eq(raid.params.ended, "time is up")


func test_any_commander_ends_the_raid_of_a_carrier_that_is_gone() -> void:
	var second := _carrier("Second", 52_000.0)
	var raid := _raid_of(second)
	second.free()
	_think()
	assert_eq(raid.params.ended, "carrier is gone")


func test_it_calls_home_the_scout_of_a_carrier_nobody_commands() -> void:
	var second := _carrier("Second", SOL.distance_to(RAN) - 50_000.0)
	var other := _seat(second, "Bridge")
	_think(other)
	var stray := _open(Objective.Type.SCOUT)
	assert_eq(stray.params.anchor_ship_id, second.ship_id)
	_think()
	assert_false(stray.is_closed(), "its commander is there")
	other.free()
	_think()
	assert_true(stray.is_closed())
	assert_eq(_open(Objective.Type.SCOUT).params.anchor_ship_id, carrier.ship_id, "its own stays out")


func test_with_its_scout_on_its_way_home_it_sends_nobody() -> void:
	_think()
	var scout := _open(Objective.Type.SCOUT)
	var id := scout.claims[0]
	var pilot := galaxy.zones.character_by_pilot_id(id)
	var data := pilot.serialize()
	pilot.free()
	var fighter := _ship(FIGHTER, raiders, SOL + way * 100_000)
	var out := fighter.spawn_crew(data)
	galaxy.state.air_groups.tag(out)
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(out)
	RaidDuty.finish(galaxy, scout, "called home")
	CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine).next_tick = 0
	_seen(SHUTTLE, SOL + way * 220_000, -way * 1200)
	_think()
	assert_false(scout.is_closed())
	assert_null(_open(Objective.Type.RAID))
