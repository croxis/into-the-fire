extends GutTest
## Dumped cargo in a save (#62): the container, its goods and its time left come
## back with the ship that dropped them, from one moment, so a reload or a crash
## neither loses nor doubles goods; and a container that is gone leaves no row.

const WATER := &"b5:water"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


## A new Sandbox with a shuttle 5 km from Babylon 5 holding 1000 water.
func _world() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: Ship
	for s in ran.get_ships():
		if s.is_station:
			b5 = s
	var shuttle := Content.instantiate(SHUTTLE) as Ship
	shuttle.position = b5.global_position + Vector3(5000, 0, 0)
	ran.add_object(shuttle)
	shuttle.cargo.add(WATER, 1000)
	return galaxy


func _stop(galaxy: Galaxy) -> void:
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()


func _continue() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	galaxy.saver.store = store
	return galaxy


func _find(galaxy: Galaxy, content_id: StringName) -> SpaceObject:
	for o in galaxy.zones.system_for_content(&"b5:ran").get_objects():
		if Content.registry.id_of(o.scene_file_path) == content_id and not o.is_queued_for_deletion():
			return o
	return null


func _container(galaxy: Galaxy) -> SpaceObject:
	return _find(galaxy, &"b5:cargo_container")


func _water(galaxy: Galaxy) -> Array:
	var ship := _find(galaxy, SHUTTLE)
	var c := _container(galaxy)
	return [ship.cargo.units(WATER) if ship else 0, c.cargo.units(WATER) if c else 0]


func test_container_goods_place_and_time_left_come_back() -> void:
	var world := _world()
	var ship := _find(world, SHUTTLE)
	ship.health = 90
	assert_eq(_water(world), [900, 100])
	var c := _container(world)
	var id := c.ship_id
	var rails := c.get_component(OrbitRails) as OrbitRails
	var place := [rails.body_id, rails.offset]
	var expires := (c.get_component(DumpedCargo) as DumpedCargo).expires_tick
	NetworkTime._tick = 600
	assert_eq(world.saver.save_now(), OK)
	_stop(world)

	var galaxy := _continue()
	assert_eq(_water(galaxy), [900, 100], "and the ship, built damaged, dropped no more")
	var back := _container(galaxy)
	assert_eq(back.ship_id, id)
	var back_rails := back.get_component(OrbitRails) as OrbitRails
	assert_eq(back_rails.body_id, place[0])
	assert_almost_eq(back_rails.offset, place[1] as Vector3, Vector3.ONE * 0.01)
	assert_true(back.on_rails())
	assert_eq((back.get_component(DumpedCargo) as DumpedCargo).expires_tick, expires)


func test_a_crash_after_dumping_takes_the_goods_back_aboard() -> void:
	var world := _world()
	assert_eq(world.saver.save_now(), OK)
	_find(world, SHUTTLE).health = 90
	_stop(world)
	assert_eq(_water(_continue()), [1000, 0])


func test_a_crash_after_picking_up_puts_the_goods_back_in_the_container() -> void:
	var world := _world()
	var ship := _find(world, SHUTTLE) as Ship
	ship.health = 90
	assert_eq(world.saver.save_now(), OK)
	var dumped := _container(world).get_component(DumpedCargo) as DumpedCargo
	ship.place(Transform3D(Basis(), dumped.object.global_position + Vector3(200, 0, 0)))
	ship.linear_velocity = OrbitRails.velocity_of(dumped.object, NetworkTime.tick)
	assert_eq(dumped.refusal_for(ship), "")
	dumped.pick_up(ship)
	assert_eq(ship.cargo.units(WATER), 1000)
	_stop(world)
	assert_eq(_water(_continue()), [900, 100])


func test_one_that_is_gone_leaves_no_rows() -> void:
	# A gone gate or station stays as a tombstone; these would pile up for good.
	var world := _world()
	_find(world, SHUTTLE).health = 90
	var id := _container(world).ship_id
	assert_eq(world.saver.save_now(), OK)
	_stop(world)
	var galaxy := _continue()
	_container(galaxy).leave()
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.flush(), OK)
	assert_eq(store.query("SELECT id FROM objects WHERE id = ?", [id]).size(), 0)
	for table in ["object_adrift", "object_cargo", "object_rails"]:
		assert_eq(store.query("SELECT * FROM %s WHERE object_id = ?" % table, [id]).size(), 0, table)


func test_a_save_from_before_dumped_cargo_gains_the_table() -> void:
	store.transaction([["CREATE TABLE objects (id BIGINT PRIMARY KEY)"], store.version_statement(16)])
	assert_eq(WorldSave.migrate(store), OK)
	assert_true(store.has_table("object_adrift"))


# Older worlds' hulls ---------------------------------------------------------

func test_ships_saved_before_their_hulls_were_raised_keep_their_share() -> void:
	var saved := WorldSave.Saved.new()
	saved.objects = ObjectSave.new()
	for entry in [[&"b5:ea_freighter_medium", 100], [&"b5:ea_shuttle_cargo", 50], [&"b5:aurora_starfury", 100],
			[&"b5:hyperion", 1000]]:
		var r := ObjectRecord.new()
		r.content_id = entry[0]
		r.health = ObjectRecord.Hull.new()
		r.health.hull = entry[1]
		r.health.system_points = PackedFloat32Array([25.0, 10.0])
		saved.objects.records.append(r)
	ContentMigrations.run(saved, ContentMigrations.known(Content.registry))
	var hulls := saved.objects.records.map(func(r: ObjectRecord) -> int: return r.health.hull)
	assert_eq(hulls, [500, 100, 200, 1000])
	assert_eq(saved.objects.records[2].health.system_points, PackedFloat32Array([50.0, 20.0]))
	assert_eq(saved.objects.records[3].health.system_points, PackedFloat32Array([25.0, 10.0]))
	ContentMigrations.run(saved, ContentMigrations.known(Content.registry))
	assert_eq(saved.objects.records[0].health.hull, 500, "once per world")
