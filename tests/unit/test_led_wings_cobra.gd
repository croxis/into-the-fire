extends GutTest
## A leader who launches from one of Babylon 5's cobra bays has their wing beside them once
## 400 m out, not 3 km from the station (owner, 2026-12-31): it isn't the way ships dock. The
## real station, turning and on its rails. The other rules: test_led_wings.gd.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ef: Faction
var b5: Ship
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	ef = galaxy.factions.create("Earthforce", true)
	ef.ranks = PackedStringArray(["Crewman", "Lieutenant"])
	ef.doctrine = FactionDoctrine.new()
	ef.wing_rules = WingRules.new()
	ef.wing_rules.pilots = {"Lieutenant": 3} as Dictionary[String, int]
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5") as Ship
	b5.ship_id = galaxy.ids.next_ship()
	(b5.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	system.add_station(b5)
	b5.faction_id = ef.faction_id
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 100_000, "test")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _fly(seconds: float) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(30, _tick, 10)
		_tick += 30
		NetworkTime._tick = _tick
		galaxy.led_wings.check(0.5)


## Anna, a Lieutenant, off an arm, with a wing of [param pilots] summoned as she goes. Null: she didn't launch.
func _launch(pilots := 0) -> Character:
	for i in pilots:
		var c := Build.npc(galaxy, b5, "Pilot %d" % i)
		galaxy.state.air_groups.add(b5.ship_id, "Alpha", c.pilot_id)
		galaxy.state.air_groups.tag(c)
	await _fly(0.5)
	var aboard := b5.spawn_crew(Character.pilot_data("Anna", ef.faction_id, 0, galaxy.ids.next_pilot(), 77, 1))
	var id := aboard.pilot_id
	galaxy.state.air_groups.add(b5.ship_id, "Alpha", id)
	galaxy.state.air_groups.tag(aboard)
	assert_eq(ShipLaunch.launch(b5, aboard, galaxy.ids), "")
	var me := galaxy.zones.character_by_pilot_id(id)
	galaxy.led_wings.summon(me)
	while me.current_ship.freeze and _tick < 60 * 120:
		await _fly(0.5)
	assert_false(me.current_ship.freeze, "off the arm")
	return me


func _wing() -> LedWing:
	return galaxy.state.led_wings.values()[0]


## Puts [param ship] [param out] m from where it left its arm, the way it left.
func _put_out(ship: Ship, out: float) -> void:
	var at := b5.global_transform.orthonormalized() * ship.left_arm_at.origin
	ship.place(Transform3D(ship.global_basis.orthonormalized(), at - ship.global_basis.orthonormalized().z * out))
	galaxy.led_wings.check(0.5)


func test_near_the_station_the_wing_comes_once_its_leader_is_clear_of_the_arm() -> void:
	var ship := (await _launch(3)).current_ship
	var order := galaxy.led_wings.order_of(_wing())
	_put_out(ship, 300.0)
	assert_eq(EscortDuty.waits_at(galaxy, order), b5, "still in the launch lane")
	_put_out(ship, 600.0)
	assert_null(EscortDuty.waits_at(galaxy, order))
	_put_out(ship, 390.0)
	assert_null(EscortDuty.waits_at(galaxy, order), "stopped just there, drifting back a little")
	order.type = Objective.Type.ESCORT
	assert_eq(EscortDuty.waits_at(galaxy, order), b5, "an escort waits as before")


func test_out_of_the_main_bay_it_waits_as_before() -> void:
	var ship := (await _launch(3)).current_ship
	ship.left_arm_of = 0
	_put_out(ship, 600.0)
	assert_eq(EscortDuty.waits_at(galaxy, galaxy.led_wings.order_of(_wing())), b5)


func test_asking_to_dock_sends_the_wing_off_the_way_in() -> void:
	var ship := (await _launch(3)).current_ship
	var order := galaxy.led_wings.order_of(_wing())
	_put_out(ship, 600.0)
	assert_null(EscortDuty.waits_at(galaxy, order))
	b5.deck.request_dock(ship)
	assert_eq(EscortDuty.waits_at(galaxy, order), b5)


func test_once_away_from_the_station_the_usual_distance_holds() -> void:
	var me := await _launch(3)
	var ship := me.current_ship
	var order := galaxy.led_wings.order_of(galaxy.led_wings.led_by(me.pilot_id))
	_put_out(ship, 600.0)
	assert_null(EscortDuty.waits_at(galaxy, order))
	_put_out(ship, 20_000.0)
	_put_out(ship, 600.0)
	assert_eq(EscortDuty.waits_at(galaxy, order), b5, "coming back to dock")


## Their leader stops as soon as they come, so that they must fly close in to the turning station.
## Where the bays are in its turn matters: from tick 1400 the leader is across its fixed upper frame,
## and pilots who turned for them right off the arm wedged against it.
func test_the_wing_forms_up_near_the_station_and_nobody_is_hurt(from_tick: int = use_parameters([0, 1400])) -> void:
	_tick = from_tick
	var ship := (await _launch(3)).current_ship
	var w := _wing()
	var ids := w.members.duplicate()
	assert_eq(ids.size(), 3)
	ship.linear_velocity -= ship.global_basis.orthonormalized().z * 30.0  # 60 m/s off the station.
	var from := _tick
	while _tick < from + 60 * 30 and EscortDuty.waits_at(galaxy, galaxy.led_wings.order_of(w)):
		await _fly(0.5)
	ship.linear_velocity = b5.motion_velocity()
	while _tick < from + 60 * 120 and not ids.all(_is_in_place.bind(ship)):
		await _fly(1.0)
	gut.p("in their places after %d s" % [(_tick - from) / 60])
	assert_true(CargoRun.is_near(ship, b5), "still near the station")
	assert_eq(w.members.size(), 3, "nobody was lost or sent home")
	for id: int in ids:
		assert_true(_is_in_place(id, ship))
		var fighter := galaxy.zones.character_by_pilot_id(id).current_ship
		assert_eq(fighter.health, fighter.max_health, "hit nothing")


func _is_in_place(id: int, leader: Ship) -> bool:
	var c := galaxy.zones.character_by_pilot_id(id)
	if c.ai_pilot.escorting() != leader:
		return false
	var spot := Formation.frame(leader) * Formation.offset_beside(c.current_ship, leader, c.ai_pilot.escort_place())
	return c.current_ship.global_position.distance_to(leader.global_position + spot) < 50.0
