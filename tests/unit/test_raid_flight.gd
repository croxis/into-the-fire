extends GutTest
## A raid flown from start to end by the NPCs' own brains (#74; owner, 2026-12-24): the
## scout sees a cargo shuttle come down the beam to Sol's beacon, three fighters launch
## from the carrier, run with it as it brakes, shoot it up without destroying it, and dock
## again.

const Ticks := preload("res://tests/unit/ticks.gd")
const FIGHTER := &"b5:raider_fighter"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const SOL := Vector3(10_000, 2000, -5000)
const RAN := SOL + Vector3(180_000, 0, 240_000)
## Another place Sol is joined to: Proxima's distance, so shuttles never get to their cruise.
const NEAR := SOL + Vector3(-76_440, 0, -101_920)

var galaxy: Galaxy
var hyperspace: System
var raiders: Faction
var ea: Faction
var carrier: Ship
var way := (RAN - SOL).normalized()  # Out along the beam the raid waits beside.
var _saved_tick := 0
var _tick := 0
var _destroyed: Array[String] = []


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	way = (RAN - SOL).normalized()
	NetworkTime._tick = 0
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
	_system("Sol", SOL)
	_system("Ran", RAN)
	_system("Near", NEAR)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = Content.instantiate(&"b5:raider_carrier")
	carrier.ship_id = galaxy.ids.next_ship()
	carrier.name = "Carrier"
	hyperspace.add_ship(carrier)
	carrier.place(Transform3D(Basis(), SOL + way * 50_000.0 + Vector3.UP * 3300.0))
	carrier.faction_id = raiders.faction_id
	for seat in ["Bridge", "Helm", "DeckControl"]:
		var who := carrier.spawn_crew(Character.pilot_data(seat, raiders.faction_id, 3, galaxy.ids.next_pilot()))
		(carrier.get_node("Consoles/" + seat) as Console).occupy(who)
	for i in 4:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = FIGHTER
		(carrier.get_component(ShipStorage) as ShipStorage).stored().append(r)
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(carrier.ship_id, "Raider Wing", id)
		galaxy.state.air_groups.tag(carrier.spawn_crew(Character.pilot_data("Raider %d" % i, raiders.faction_id, 0, id)))
	CommanderRaid.clock_of(galaxy, raiders, raiders.doctrine).next_tick = 0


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


func _fly(seconds: float, per_frame := 10) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, per_frame)
		_tick += 20


## A loaded cargo shuttle [param out] metres from Sol's beacon, flown there by an NPC, as fast
## as one that has begun to brake.
func _shuttle(out: float, speed := 1350.0, bound := "Sol") -> Ship:
	var s: Ship = Content.instantiate(SHUTTLE)
	s.ship_id = galaxy.ids.next_ship()
	s.name = "Shuttle"
	hyperspace.add_ship(s)
	s.place(Transform3D(Basis.looking_at(-way), SOL + way * out))
	s.linear_velocity = -way * minf(speed, sqrt(2.0 * RaidDuty.PREY_BRAKES * out))
	s.faction_id = ea.faction_id
	s.cargo.add(WATER, 300)
	s.destroyed.connect(func(o: SpaceObject) -> void: _destroyed.append(String(o.name)))
	var pilot := s.spawn_crew(Character.pilot_data("Trader", ea.faction_id, 1, galaxy.ids.next_pilot()))
	for console: Console in s.find_children("*", "Console", true, false):
		if console.get_capability(HelmCapability):
			console.occupy(pilot)
	galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, ea.faction_id,
			{"destination": bound}, "Travel to " + bound)
	return s


func _raiders_aboard() -> int:
	return carrier.get_crew().filter(func(c: Character) -> bool: return c.wing != "").size()


func test_a_raid_from_launch_to_landing() -> void:
	await _raid(260_000.0, 1350.0)


func test_a_raid_on_a_beam_so_short_the_shuttle_never_cruises() -> void:
	# As from Sol to Proxima: less than three minutes from gate to gate.
	way = (NEAR - SOL).normalized()
	carrier.place(Transform3D(Basis(), SOL + way * 50_000.0 + Vector3.UP * 3300.0))
	await _raid(125_000.0, 800.0)


func test_a_raid_on_a_shuttle_that_only_passes_the_beacon() -> void:
	# On to Near, turning at Sol about as sharply as from Babylon 5 to Proxima (#109).
	_system_moved("Near", SOL - way.rotated(Vector3.UP, deg_to_rad(73.0)) * 127_400.0)
	await _raid(260_000.0, 1350.0, "Near")


func _system_moved(title: String, to: Vector3) -> void:
	(hyperspace.get_node("ships/%s Beacon" % title) as SpaceObject).place(Transform3D(Basis(), to))
	galaxy.zones.get_system(title).hyperspace_point = to


## A shuttle [param out] metres from Sol's beacon, going at [param speed] to [param bound], is raided.
func _raid(out: float, speed: float, bound := "Sol") -> void:
	# The scout at its post already: its way out takes minutes.
	await _fly(2.0)
	var scout := CommanderRaid.order_of(galaxy, raiders, Objective.Type.SCOUT)
	assert_not_null(scout)
	while _tick < 60 * 40 and _raiders_aboard() == 4:
		await _fly(1.0)
	var watcher := galaxy.zones.character_by_pilot_id(scout.claims[0]).current_ship
	assert_eq(watcher.is_capital, false, "the scout is out")
	watcher.place(Transform3D(Basis(), scout.params.position))
	watcher.linear_velocity = Vector3.ZERO
	var shuttle := _shuttle(out, speed, bound)
	var id := shuttle.ship_id
	var raid: Objective = null
	var hull := 200
	var log_from := _tick
	while _tick < log_from + 60 * 60 * 12 and not (raid and raid.is_closed() and _raiders_aboard() >= 3):
		# Trees tick once a frame: at ten ticks to one the carrier launches three times too
		# slowly, and a pilot aims by where its ship was at the last frame.
		var per_frame := 4
		if raid and raid.params.has("ended"):
			# Over: only the homecoming is left, and it takes minutes of game time (a
			# wall-clock cap in CI cut it short at 4 ticks a frame).
			per_frame = 10
		elif is_instance_valid(shuttle) and shuttle.global_position.distance_to(SOL) < 75_000.0:
			per_frame = 1
		await _fly(1.0, per_frame)
		if raid == null:
			raid = CommanderRaid.order_of(galaxy, raiders, Objective.Type.RAID)
			if raid:
				gut.p("raid sent at %d s" % ((_tick - log_from) / 60))
		if is_instance_valid(shuttle) and shuttle.health != hull:
			hull = shuttle.health
			gut.p("%d s: hull %d, %.1f km from the beacon" % [(_tick - log_from) / 60, hull,
					shuttle.global_position.distance_to(SOL) / 1000.0])
		if raid and raid.params.has("ended") and not has_meta("said"):
			set_meta("said", true)
			gut.p("%d s: over, %s" % [(_tick - log_from) / 60, raid.params.ended])
	gut.p("all aboard at %d s" % ((_tick - log_from) / 60))
	assert_not_null(raid)
	assert_eq(raid.params.prey_id, id)
	assert_eq(_destroyed, [] as Array[String], "not destroyed by accident")
	assert_true(raid.is_closed(), "over: %s" % raid.params.get("ended"))
	# How far they get before the gate varies with the smallest change (hull 32 to 61 of 200
	# seen): not destroyed, and at least half shot away, when it starts to drop cargo.
	assert_between(hull, 1, 100)
	assert_gte(_raiders_aboard(), 3, "all three home; the scout stays out")

