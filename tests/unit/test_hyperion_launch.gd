extends GutTest
## Launching from the Hyperion, whose bays open to its sides (owner's playtest, 2026-12-27):
## fighters launched facing its bow, turned for their patrol and wedged against the bay's
## wall. All three bays stayed taken, and a player's launch waited for ever.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var hyperion: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.start_new_world()  # The Sandbox, the default.
	for ship in galaxy.zones.get_system("Sol").get_ships():
		if ship.name == "EASS Hyperion":
			hyperion = ship


func after_each() -> void:
	NetworkTime._tick = 0


func _fighters_out() -> Array[Ship]:
	var out: Array[Ship] = []
	for ship in System.find_for(hyperion).get_ships():
		if ship != hyperion and not ship.is_station and ship.ownership and ship.ownership.home_id == hyperion.ship_id:
			out.append(ship)
	return out


func test_the_patrol_flies_out_and_leaves_the_bays_to_a_player() -> void:
	hyperion.faction.get_doctrine().capital_ship_patrols.own_system_by_gate = 3  # One for each bay.
	await Ticks.run(900, 1)
	var patrol := _fighters_out()
	assert_eq(patrol.size(), 3, "its patrol, one from each bay")
	for fighter in patrol:
		assert_gt(fighter.global_position.distance_to(hyperion.global_position), 300.0, "%s is well clear" % fighter.name)
	var earthforce := galaxy.factions.find_by_name("Earthforce")
	var me := galaxy.spawns.enter_world(hyperion, "New Pilot", earthforce, 0, 7)
	hyperion.ready_room().take(me)
	assert_eq(ShipLaunch.launch_player(hyperion, 7, galaxy.ids), "")
	assert_eq(hyperion.deck.launches_waiting(), 0, "a bay is free: no wait")
	var mine := galaxy.zones.player_character(7).current_ship
	assert_ne(mine, hyperion, "out in their fighter")
	var bay := mine.global_position - hyperion.global_position
	await Ticks.run(600, 901)
	assert_gt((mine.global_position - hyperion.global_position).distance_to(bay), 80.0, "hands off, it drifts out at 10 m/s")


func test_a_fighter_launches_facing_out_of_its_bay() -> void:
	for i in 3:
		var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
		System.find_for(hyperion).add_ship(fighter)
		var spawn: Array = hyperion.find_free_spawner()
		spawn[0].spawn_ship(fighter)
		var room := PhysicsTestMotionParameters3D.new()
		room.from = fighter.global_transform
		room.motion = -fighter.global_basis.z.normalized() * 400.0
		assert_false(PhysicsServer3D.body_test_motion(fighter.get_rid(), room), "bay %d: nothing ahead of it" % (i + 1))
		fighter.free()
