extends GutTest
## ShipPart: a ship's damageable systems in words its pilot knows ("top left main
## engine", not "Thruster5"), worked out from where each sits and which way it pushes (#91).

var galaxy: Galaxy
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)


func _ship(id: StringName) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	return ship


## The name of the part of [param ship] that the system at [param path] belongs to.
func _name_of(ship: Ship, path: String) -> String:
	var health := SystemHealth.of(ship.get_node(path))
	for part in ShipPart.all_of(ship):
		if part.healths.has(health):
			return part.name
	return ""


func test_a_starfurys_engines_are_named_as_its_pilot_sees_them() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	assert_eq(_name_of(fighter, "Engines/Thruster5"), "Top left main engine")
	assert_eq(_name_of(fighter, "Engines/Thruster8"), "Bottom right main engine")
	assert_eq(_name_of(fighter, "Engines/Thruster"), "Top right reverse engine")
	assert_eq(_name_of(fighter, "Engines/Thruster10"), "Bottom left side jet")
	assert_eq(_name_of(fighter, "Engines/Thruster15"), "Top right vertical jet")
	assert_eq(_name_of(fighter, "Guns/Gun4"), "Top left gun")


func test_which_way_the_ship_points_does_not_matter() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	fighter.place(Transform3D(Basis.from_euler(Vector3(1.0, 2.5, 3.0)), Vector3(5000, -200, 900)))
	assert_eq(_name_of(fighter, "Engines/Thruster5"), "Top left main engine")


func test_each_of_a_starfurys_systems_has_a_name_of_its_own() -> void:
	var fighter := _ship(&"b5:aurora_starfury")
	assert_eq(ShipPart.all_of(fighter).size(), fighter.system_healths.size())


func test_other_ships_say_only_what_tells_their_engines_apart() -> void:
	var raider := _ship(&"b5:raider_fighter")
	assert_eq(_name_of(raider, "Engines/Thruster"), "Left main engine", "level with the other: no top or bottom")
	assert_eq(_name_of(raider, "Engines/Thruster_cold5"), "Right forward jet", "far weaker than its main engines")
	var hyperion := _ship(&"b5:hyperion")
	assert_eq(_name_of(hyperion, "Engines/Thruster"), "Centre main engine")
	assert_eq(_name_of(hyperion, "Engines/Thruster2"), "Left main engine")
	assert_eq(_name_of(hyperion, "Engines/JetBowPort"), "Front left side jet")
	assert_eq(_name_of(hyperion, "Spawner"), "Launch bays")
	var freighter := _ship(&"b5:ea_freighter_medium")
	assert_eq(_name_of(freighter, "Engines/Thruster"), "Main engine", "its only one")


func test_every_ship_accounts_for_every_system_once_under_different_names() -> void:
	for id: StringName in [&"b5:aurora_starfury", &"b5:raider_fighter", &"b5:hyperion", &"b5:ea_shuttle_cargo",
			&"b5:ea_freighter_medium", &"b5:raider_carrier"]:
		var ship := _ship(id)
		var names := {}
		var count := 0
		for part in ShipPart.all_of(ship):
			assert_false(names.has(part.name), "%s: %s twice" % [id, part.name])
			names[part.name] = true
			count += part.healths.size()
		assert_eq(count, ship.system_healths.size(), id)


func test_a_turrets_guns_are_one_part() -> void:
	var hyperion := _ship(&"b5:hyperion")
	var guns := hyperion.get_node("Guns").find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is Gun)
	var first := SystemHealth.of(guns[0])
	var part: ShipPart = ShipPart.all_of(hyperion).filter(func(p: ShipPart) -> bool: return p.healths.has(first))[0]
	assert_string_contains(part.name, "turret")
	assert_true(part.healths.has(SystemHealth.of(guns[1])))
	first.points = 0.0
	assert_almost_eq(part.efficiency(), 1.0 - 1.0 / part.healths.size(), 0.001)
	assert_false(part.is_lost(), "its other guns still fire")
	for h in part.healths:
		h.points = 0.0
	assert_true(part.is_lost())
