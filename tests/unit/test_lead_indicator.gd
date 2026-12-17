extends GutTest
## LeadIndicator (fighter UI pass, first slice): a pip where the player must
## put their guns for bolts to meet the selected ship, and a cross where the
## guns point now, at the pip's range.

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


func _pilot(ship: Ship) -> Character:
	return ship.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))


func test_a_bolt_fired_along_the_lead_meets_the_target() -> void:
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -1000))
	own.linear_velocity = Vector3(0, 40, 0)
	enemy.linear_velocity = Vector3(100, 0, 0)
	var aim := LeadIndicator.aim_at(own, enemy)
	assert_false(aim.is_empty())
	var to_pip: Vector3 = aim.pip - aim.muzzle
	var t := to_pip.length() / 765.0
	var bolt: Vector3 = aim.muzzle + (to_pip.normalized() * 765.0 + own.linear_velocity) * t
	assert_almost_eq(bolt, enemy.global_position + enemy.linear_velocity * t, Vector3.ONE * 0.01)
	assert_gt(aim.pip.x, 50.0, "ahead of it")


func test_the_cross_is_where_the_guns_point_at_the_pips_range() -> void:
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(300, 0, -1000))
	var aim := LeadIndicator.aim_at(own, enemy)
	assert_almost_eq(aim.cross.distance_to(aim.muzzle), aim.pip.distance_to(aim.muzzle), 0.01)
	assert_almost_eq((aim.cross - aim.muzzle).normalized(), Vector3.FORWARD, Vector3.ONE * 0.001, "ahead")


func test_a_client_leads_by_the_velocity_the_ship_is_drawn_with() -> void:
	# On a client another ship is kinematic and its linear_velocity reads zero.
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -1000))
	assert_eq(enemy.snapshots.velocity(), Vector3.ZERO)
	var s := FlightIntegrator.FlightState.new()
	s.transform = Transform3D(Basis(), Vector3(0, 0, -1000))
	s.linear_velocity = Vector3(100, 0, 0)
	enemy.snapshots.drawing_forced = true
	enemy.snapshots.take(10, s, 0.0)
	enemy.snapshots.show(10.0)
	assert_eq(enemy.linear_velocity, Vector3.ZERO)
	assert_eq(enemy.snapshots.velocity(), Vector3(100, 0, 0))
	assert_gt(LeadIndicator.aim_at(own, enemy).pip.x, 50.0)


func test_a_ship_flown_here_gives_its_own_velocity() -> void:
	var ship := _ship(&"b5:aurora_starfury", narn, Vector3.ZERO)
	ship.linear_velocity = Vector3(0, 0, -70)
	assert_eq(ship.snapshots.velocity(), Vector3(0, 0, -70))


func test_no_lead_on_a_ship_no_bolt_can_reach() -> void:
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var enemy := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -1000))
	enemy.linear_velocity = Vector3(0, 0, -2000)
	assert_true(LeadIndicator.aim_at(own, enemy).is_empty(), "outruns the bolts")
	enemy.linear_velocity = Vector3.ZERO
	enemy.place(Transform3D(Basis(), Vector3(0, 0, -9000)))
	assert_true(LeadIndicator.aim_at(own, enemy).is_empty(), "bolts are gone after 10 s, 7.65 km")


func test_only_whoever_fires_a_gun_has_one() -> void:
	var fighter := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var pilot := _pilot(fighter)
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	cockpit.occupy(pilot)
	assert_eq(LeadIndicator.armed_system(pilot), fighter.get_node("Guns"))
	cockpit.vacate()
	assert_null(LeadIndicator.armed_system(pilot), "not at the console")
	assert_null(LeadIndicator.armed_system(null))


func test_a_turret_gunner_gets_a_lead_along_the_turret() -> void:
	var hyperion := _ship(&"b5:hyperion", aircrew, Vector3(5000, 0, 0))
	var gunner := _pilot(hyperion)
	var checked := 0
	for console in hyperion.get_node("Consoles").get_children():
		if not console is Console or not (console as Console).occupy(gunner):
			continue
		var system := LeadIndicator.armed_system(gunner)
		if system is Turret:
			var turret := system as Turret
			var enemy := _ship(&"b5:aurora_starfury", narn, turret.gun_axis_origin() + turret.gun_axis() * 800.0)
			var aim := LeadIndicator.aim_at(hyperion, enemy, turret)
			assert_false(aim.is_empty(), "%s: a target ahead of the turret" % console.name)
			if not aim.is_empty():
				assert_almost_eq((aim.cross - aim.muzzle).normalized(), turret.gun_axis(), Vector3.ONE * 0.001)
			checked += 1
		(console as Console).vacate()
	assert_gt(checked, 0, "the Hyperion has turret consoles")


func test_a_wingmate_gets_a_lead_too() -> void:
	# The lead is drawn for any ship the guns reach, friend or foe: aim_at takes no side.
	var own := _ship(&"b5:aurora_starfury", aircrew, Vector3.ZERO)
	var wingmate := _ship(&"b5:aurora_starfury", aircrew, Vector3(0, 0, -1000))
	wingmate.linear_velocity = Vector3(100, 0, 0)
	assert_false(LeadIndicator.aim_at(own, wingmate).is_empty())
