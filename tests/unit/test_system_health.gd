extends GutTest
## Ship systems' own health (consoles slice 2, owner 2026-11-29): a hit takes
## the hull down and the system nearest it too; a system works linearly with
## its health and not at all destroyed. Thrusters push less, guns fire slower
## then not at all, launch bays stop launching. Synced to clients.

var galaxy: Galaxy
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.factions.create("Earth Alliance")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, at := Vector3.ZERO) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.transform = Transform3D(Basis(), at)
	system.add_ship(ship)
	return ship


func test_ships_get_health_on_their_systems() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	for t in starfury.get_node("Engines").get_children():
		assert_not_null(SystemHealth.of(t), "%s has health" % t.name)
	var guns := starfury.get_node("Guns").get_children().filter(func(g: Node) -> bool: return g is Gun)
	assert_false(guns.is_empty())
	for g in guns:
		assert_not_null(SystemHealth.of(g))
	assert_eq(SystemHealth.of(starfury.get_node("Engines").get_child(0)).max_points,
			starfury.max_health * SystemHealth.DEFAULT_SHARE, "a quarter of the hull")
	var hyperion := _ship(&"b5:hyperion", Vector3(0, 0, 50000))
	assert_not_null(SystemHealth.of(hyperion.get_node("Spawner")), "its launch bays")
	assert_eq(hyperion.system_healths.size(), 58, "17 thrusters, the bays and 4 guns in each of 10 turrets")


func test_a_system_works_linearly_with_its_health() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	var thruster: Node3D = starfury.get_node("Engines").get_child(0)
	var h := SystemHealth.of(thruster)
	h.damage(h.max_points * 0.6)
	assert_almost_eq(h.efficiency(), 0.4, 0.001)
	assert_almost_eq(thruster.health, 0.4, 0.001, "its force scales with it")
	h.damage(h.max_points)
	assert_true(h.is_destroyed())
	assert_eq(thruster.health, 0.0, "destroyed: no force")


func test_a_hit_takes_down_the_hull_and_the_nearest_system() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	var thruster: Node3D = starfury.get_node("Engines").get_child(0)
	var hull := starfury.health
	starfury.take_shot(10.0, null, thruster.global_position)
	assert_eq(starfury.health, hull - 10, "the hull takes it")
	var h := SystemHealth.of(thruster)
	assert_eq(h.points, h.max_points - 10.0, "so does the thruster it struck")


func test_a_hit_away_from_every_system_hurts_only_the_hull() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	starfury.take_shot(10.0, null, starfury.global_position + Vector3(0, 500, 0))
	for h in starfury.system_healths:
		assert_eq(h.points, h.max_points)
	starfury.take_shot(10.0, null)  # No position: hull only, as before.
	assert_eq(starfury.health, starfury.max_health - 20)


func test_a_damaged_gun_fires_slower_and_a_destroyed_one_not_at_all() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	var gun: Gun = starfury.get_node("Guns").get_children().filter(func(g: Node) -> bool: return g is Gun)[0]
	var cooldown := gun.cooldown_ticks()
	var h := SystemHealth.of(gun)
	h.damage(h.max_points * 0.5)
	assert_true(gun.fire_at(1000))
	assert_false(gun.fire_at(1000 + cooldown), "at half health, half as often")
	assert_true(gun.fire_at(1000 + cooldown * 2))
	h.damage(h.max_points)
	assert_false(gun.fire_at(5000), "destroyed")


func test_weapons_are_unavailable_once_every_gun_is_destroyed() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	var weapons := (starfury.get_node("Consoles/Cockpit") as Console).get_capability(WeaponsCapability)
	assert_true(weapons.is_available())
	for g in starfury.get_node("Guns").get_children():
		if g is Gun:
			SystemHealth.of(g).damage(1e9)
	assert_false(weapons.is_available())


func test_destroyed_launch_bays_launch_nothing() -> void:
	var hyperion := _ship(&"b5:hyperion")
	assert_false(hyperion.find_free_spawner().is_empty())
	SystemHealth.of(hyperion.get_node("Spawner")).damage(1e9)
	assert_eq(hyperion.find_free_spawner(), [])


func test_the_nearer_of_two_systems_takes_the_hit() -> void:
	var starfury := _ship(&"b5:aurora_starfury")
	var thrusters := starfury.get_node("Engines").get_children()
	var a: Node3D = thrusters[0]
	var at := a.global_position + Vector3(0.1, 0, 0)
	assert_eq(SystemHealth.hit_by(starfury, at), SystemHealth.of(a))


func test_a_hit_near_a_launch_bay_damages_the_bays() -> void:
	var hyperion := _ship(&"b5:hyperion")
	var bay: Node3D = hyperion.get_node("Spawner/Bay1")
	assert_eq(SystemHealth.hit_by(hyperion, bay.global_position), SystemHealth.of(hyperion.get_node("Spawner")))


func test_damaged_thrusters_give_less_thrust() -> void:
	var hyperion := _ship(&"b5:hyperion")
	var engines: Node = hyperion.get_node("Engines")
	var full: float = engines.max_force_along(Vector3.FORWARD)
	for t in engines.get_children():
		SystemHealth.of(t).damage(SystemHealth.of(t).max_points * 0.5)
	assert_almost_eq(engines.max_force_along(Vector3.FORWARD), full * 0.5, full * 0.001,
			"braking and flips plan with what is left")


func test_system_health_reaches_clients_with_the_ship() -> void:
	var server_copy := _ship(&"b5:aurora_starfury")
	server_copy.system_healths[0].damage(20.0)
	var client_copy: Ship = Content.instantiate(&"b5:aurora_starfury")
	client_copy.system_points = server_copy.system_points  # Spawn state, set before it enters.
	add_child_autofree(client_copy)
	assert_eq(client_copy.system_healths[0].points, server_copy.system_healths[0].points)
	var sync := server_copy.get_node("MultiplayerSynchronizer") as MultiplayerSynchronizer
	assert_true(sync.replication_config.has_property(^".:system_points"))
	assert_true(sync.replication_config.property_get_spawn(^".:system_points"))
