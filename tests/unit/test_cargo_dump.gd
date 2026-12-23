extends GutTest
## A damaged cargo ship dumps cargo (#62; owner, 2026-12-22 and 23): below half its
## hull, a tenth of its cargo for every tenth of hull it loses, each in a
## container of its own; destroyed, it leaves half of what is still aboard.
## Goods only move between holds: none is lost or doubled but what burns.

const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"

var galaxy: Galaxy
var system: System
var ship: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	ship = _add(&"b5:ea_shuttle_cargo", Vector3(5000, 0, 0))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _add(content_id: StringName, at := Vector3.ZERO) -> Ship:
	var s := Content.instantiate(content_id) as Ship
	s.position = at
	system.add_object(s)
	return s


func _containers() -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for o in system.get_objects():
		if o.get_component(DumpedCargo) and not o.is_queued_for_deletion():
			out.append(o)
	return out


func _adrift(good_id := WATER) -> int:
	var units := 0
	for c in _containers():
		units += c.cargo.units(good_id)
	return units


## Its hull at [param percent] of its maximum.
func _hurt(s: Ship, percent: float) -> void:
	s.health = roundi(s.max_health * percent / 100.0)


# When and how much -----------------------------------------------------------

func test_the_owners_hulls() -> void:
	# Owner, 2026-12-23: at 100 each, one Starfury killed them in 1.3 s.
	for id: StringName in {&"b5:ea_freighter_medium": 500, &"b5:ea_shuttle_cargo": 200, &"b5:aurora_starfury": 200}:
		var expected: int = {&"b5:ea_freighter_medium": 500, &"b5:ea_shuttle_cargo": 200, &"b5:aurora_starfury": 200}[id]
		assert_eq(Content.registry.scene_property(id, &"max_health", 100), expected, id)


func test_cargo_ships_and_the_raider_carrier_dump_and_others_do_not() -> void:
	for id in Content.registry.ids(&"ship"):
		var s: SpaceObject = autofree(Content.instantiate(id))
		assert_eq(s.get_component(CargoDump) != null,
				id in [&"b5:ea_freighter_medium", &"b5:ea_shuttle_cargo", &"b5:raider_carrier"], id)


func test_down_to_half_its_hull_it_dumps_nothing() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 50)
	assert_eq(_containers().size(), 0)
	assert_eq(ship.cargo.units(WATER), 1000)


func test_each_tenth_of_hull_below_half_drops_a_tenth_of_its_cargo() -> void:
	ship.cargo.add(WATER, 500)
	ship.cargo.add(FOOD, 100)
	var dropped := 0
	for percent in [49, 39, 29, 19, 9]:
		_hurt(ship, percent)
		dropped += 1
		assert_eq(_containers().size(), dropped, "at %d%%" % percent)
		assert_eq(ship.cargo.units(WATER), 500 - 50 * dropped)
		assert_eq(ship.cargo.units(FOOD), 100 - 10 * dropped)
	assert_eq(_adrift(WATER), 250)
	assert_eq(_adrift(FOOD), 50)


func test_damage_within_the_same_tenth_drops_no_more() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 48)
	_hurt(ship, 45)
	_hurt(ship, 41)
	assert_eq(_containers().size(), 1)
	assert_eq(_adrift(), 100)


func test_one_big_hit_drops_one_container_with_all_it_cost() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 25)  # Past 50, 40 and 30%.
	assert_eq(_containers().size(), 1)
	assert_eq(_adrift(), 300)
	assert_eq(ship.cargo.units(WATER), 700)


func test_repairs_drop_nothing() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 45)
	_hurt(ship, 100)
	assert_eq(_containers().size(), 1)


func test_an_empty_ship_drops_no_container() -> void:
	_hurt(ship, 5)
	ship.destroy()
	assert_eq(_containers().size(), 0)


func test_a_ship_built_already_damaged_drops_nothing() -> void:
	# A save's record or a jump sets its hull before it is in the world.
	var hurt := Content.instantiate(&"b5:ea_shuttle_cargo") as Ship
	hurt.health = 20
	hurt.cargo.add(WATER, 100)
	system.add_ship(hurt)
	assert_eq(_containers().size(), 0)
	assert_eq(hurt.cargo.units(WATER), 100)


# Destroyed -------------------------------------------------------------------

func test_half_of_what_is_aboard_survives_it() -> void:
	ship.cargo.add(WATER, 101)
	ship.cargo.add(FOOD, 1)
	ship.health = 0
	assert_eq(_containers().size(), 1, "killed outright: one container, none on the way down")
	assert_eq(_adrift(WATER), 51)
	assert_eq(_adrift(FOOD), 1, "the odd unit survives")


func test_a_ship_that_leaves_drops_nothing() -> void:
	ship.cargo.add(WATER, 100)
	ship.leave()  # Another zone, or the world ending.
	assert_eq(_containers().size(), 0)


func test_a_ship_already_docked_or_moved_drops_nothing_more() -> void:
	# Its node stays until the end of the frame, and shots can still hit it: its
	# cargo is in the hangar's record (or the new zone's ship) by then.
	ship.cargo.add(WATER, 1000)
	ship.queue_free()
	_hurt(ship, 45)
	ship.health = 0
	assert_eq(_containers().size(), 0)


# The container ---------------------------------------------------------------

func test_it_is_near_the_ship_nobodys_and_not_in_the_way() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 45)
	var c := _containers()[0]
	assert_between(c.global_position.distance_to(ship.global_position), ship.visual_radius(), 300.0)
	assert_eq(c.faction_id, FactionRegistry.NO_FACTION)
	assert_ne(c.ship_id, 0)
	assert_eq(c.collision_layer, 0, "a ship can't be pushed by what it drops")
	assert_eq(c.collision_mask, 0)
	assert_false(c.takes_fire)


func test_a_side_that_senses_it_is_told_and_one_that_does_not_is_not() -> void:
	ship.cargo.add(WATER, 1000)
	_hurt(ship, 45)
	var c := _containers()[0]
	var near := _add(&"b5:aurora_starfury", ship.position + Vector3(15000, 0, 0))
	var far := _add(&"b5:aurora_starfury", ship.position + Vector3(60000, 0, 0))
	assert_true(near.sensor_check(c))
	assert_false(far.sensor_check(c))
	assert_has(Interest.picture([near], {near: near.detected_ships}), c, "nobody's, and still shown")


func test_a_lost_contact_with_it_fades_where_it_was() -> void:
	# Another object's ghost stays for good, but this one's ID never comes back.
	galaxy.start_new_world()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var c := Content.instantiate(&"b5:cargo_container") as SpaceObject
	c.position = ran.ephemeris.position_of(&"babylon_5", System.seconds_at(NetworkTime.tick)) + Vector3(5000, 0, 0)
	DumpedCargo.hold_beside_body(c, ran)
	ran.add_object(c)
	var data := FogOfWar.contact_data(c, NetworkTime.tick)
	assert_false(data["immobile"])
	var rails := c.get_component(OrbitRails) as OrbitRails
	assert_eq(data["body"], rails.body_id)
	assert_eq(data["velocity"], rails.velocity(), "still, beside its body")
	assert_gt((data["velocity"] as Vector3).length(), 100.0)


func test_clients_can_be_sent_it() -> void:
	var c := Content.instantiate(&"b5:cargo_container") as SpaceObject
	autofree(c)
	var config := (c.get_node("MultiplayerSynchronizer") as MultiplayerSynchronizer).replication_config
	for property in [^".:transform", ^".:ship_id", ^".:component_state"]:
		assert_true(config.has_property(property) and config.property_get_spawn(property), str(property))


# In orbit --------------------------------------------------------------------

func test_it_stays_put_beside_the_body_its_ship_was_near() -> void:
	# Babylon 5 moves 37.6 m a tick: a container left in zone space would be gone.
	galaxy.start_new_world()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: Ship
	for s in ran.get_ships():
		if s.is_station:
			b5 = s
	var shuttle := Content.instantiate(&"b5:ea_shuttle_cargo") as Ship
	shuttle.position = b5.global_position + Vector3(5000, 0, 0)
	ran.add_ship(shuttle)
	shuttle.cargo.add(WATER, 100)
	_hurt(shuttle, 45)
	var c: SpaceObject
	for o in ran.get_objects():
		if o.get_component(DumpedCargo):
			c = o
	assert_true(c.on_rails())
	var apart := c.global_position - b5.global_position
	assert_lt(apart.length(), 6000.0)
	for tick in range(NetworkTime.tick, NetworkTime.tick + 600, 60):
		var there := (c.get_component(OrbitRails) as OrbitRails).transform_after(tick).origin
		var b5_there := (b5.get_component(OrbitRails) as OrbitRails).transform_after(tick).origin
		assert_almost_eq(there - b5_there, apart, Vector3.ONE * 60.0)
