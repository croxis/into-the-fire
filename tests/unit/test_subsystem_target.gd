extends GutTest
## Fighter UI pass (owner, 2026-12-03): the lead pip shows only for the
## selected target (T) and the captain's priority target, and Y picks one
## of the target's damageable subsystems (SystemHealth) to aim at.

var galaxy: Galaxy
var system: System
var aircrew: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(id)
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = faction.faction_id
	s.place(Transform3D(Basis(), at))
	return s


func test_the_pip_is_for_the_target_and_the_priority_only() -> void:
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var a := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -800))
	var b := _ship(&"b5:aurora_starfury", narn, Vector3(100, 0, -800))
	assert_eq(LeadIndicator.lead_targets(own, null, null), [] as Array[SpaceObject], "neither: no pip")
	assert_eq(LeadIndicator.lead_targets(own, a, null), [a] as Array[SpaceObject])
	assert_eq(LeadIndicator.lead_targets(own, null, b), [b] as Array[SpaceObject], "the priority alone")
	assert_eq(LeadIndicator.lead_targets(own, a, b), [a, b] as Array[SpaceObject], "both")
	assert_eq(LeadIndicator.lead_targets(own, a, a), [a] as Array[SpaceObject], "one pip when they are the same")
	assert_eq(LeadIndicator.lead_targets(own, own, null), [] as Array[SpaceObject], "never its own ship")


func test_y_steps_through_the_subsystems_then_back_to_the_hull() -> void:
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -800))
	var list := TargetSelector.subsystems_of(enemy)
	assert_gt(list.size(), 1, "a Starfury has thrusters and guns")
	assert_eq(TargetSelector.next_subsystem(list, null), list[0], "first press: the first")
	assert_eq(TargetSelector.next_subsystem(list, list[0]), list[1])
	assert_null(TargetSelector.next_subsystem(list, list[list.size() - 1]), "past the last: the whole ship")
	assert_null(TargetSelector.next_subsystem([] as Array[SystemHealth], null), "none aboard")


func test_destroyed_subsystems_are_skipped() -> void:
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -800))
	var all := SystemHealth.all_of(enemy)
	all[0].points = 0.0
	var list := TargetSelector.subsystems_of(enemy)
	assert_eq(list.size(), all.size() - 1)
	assert_false(list.has(all[0]))
	assert_eq(TargetSelector.subsystems_of(null), [] as Array[SystemHealth])


func test_the_selector_keeps_a_subsystem_of_its_target_only() -> void:
	var selector: TargetSelector = galaxy.hud.targets
	var a := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -800))
	var b := _ship(&"b5:aurora_starfury", narn, Vector3(100, 0, -800))
	selector.cycle_subsystem()
	assert_null(selector.subsystem(), "no target, no subsystem")
	selector.select(a)
	selector.cycle_subsystem()
	assert_eq(selector.subsystem(), TargetSelector.subsystems_of(a)[0])
	selector.select(b)
	assert_null(selector.subsystem(), "a new target starts on its hull")


func test_cycling_goes_on_from_a_destroyed_subsystem() -> void:
	var selector: TargetSelector = galaxy.hud.targets
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -800))
	var parts := TargetSelector.subsystems_of(enemy)
	selector.select(enemy)
	selector.cycle_subsystem()
	selector.cycle_subsystem()
	assert_eq(selector.subsystem(), parts[1])
	parts[1].points = 0.0
	assert_eq(selector.subsystem(), parts[1], "still shown, at 0%")
	selector.cycle_subsystem()
	assert_eq(selector.subsystem(), parts[2], "the next one, not back to the first")
	for i in range(2, parts.size()):
		parts[i].points = 0.0
	selector.cycle_subsystem()
	assert_null(selector.subsystem(), "none left after it: the whole ship")
	selector.cycle_subsystem()
	assert_eq(selector.subsystem(), parts[0], "and round again, past the destroyed")


func test_the_pip_leads_the_subsystem() -> void:
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var enemy := _ship(&"b5:hyperion", narn, Vector3(0, 0, -1500))
	var thruster := enemy.get_node("Engines").get_child(0) as Node3D
	var h := SystemHealth.of(thruster)
	assert_almost_eq(h.aim_point(), thruster.global_position, Vector3.ONE * 0.001)
	var hull := LeadIndicator.aim_at(own, enemy)
	var sub := LeadIndicator.aim_at(own, enemy, null, h.aim_point())
	assert_false(sub.is_empty())
	assert_almost_eq(sub.pip, thruster.global_position, Vector3.ONE * 0.01, "standing still: the pip is on it")
	assert_gt(sub.pip.distance_to(hull.pip), 1.0, "not the hull's middle")


func test_launch_bays_are_aimed_at_a_bay() -> void:
	var hyperion := _ship(&"b5:hyperion", narn, Vector3(0, 0, -1500))
	var h := SystemHealth.of(hyperion.get_node("Spawner"))
	assert_almost_eq(h.aim_point(), (hyperion.get_node("Spawner/Bay1") as Node3D).global_position,
			Vector3.ONE * 0.001)
	assert_eq(h.label(), "Launch bays")


func test_subsystem_labels() -> void:
	var hyperion := _ship(&"b5:hyperion", narn, Vector3(0, 0, -1500))
	var thruster := SystemHealth.of(hyperion.get_node("Engines/Thruster3"))
	assert_eq(thruster.label(), "Thruster3")
	thruster.points = thruster.max_points / 2.0
	assert_eq(TargetSelector.subsystem_text(thruster), "Thruster3 50%")
	for h in SystemHealth.all_of(hyperion):
		assert_false(h.label().begins_with("Guns/"), h.label())
