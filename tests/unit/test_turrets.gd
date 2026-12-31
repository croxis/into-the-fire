extends GutTest
## Turrets (owner, 2026-11-29): a tick-driven angle gimbal, one console per
## turret (TurretCapability + WeaponsCapability), firing only with a gunner.
## NPC gunners aim at the lead point and fire through the players' trigger
## path; players turn it with their rotation controls. Fire events name guns
## by their place in Ship.guns.list, at any depth.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var narn: Faction
var hyperion: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	narn = galaxy.factions.create("Narn Regime")
	galaxy.factions.set_score(narn, ea, -30)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	hyperion = _ship(&"b5:hyperion", ea, Vector3.ZERO)
	_arm(hyperion)


func _ship(id: StringName, faction: Faction, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.transform = Transform3D(Basis(), at)
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	return ship


## The turrets' guns get the owner's placeholder stats if the scene has none
## saved yet (heavy, slow: 10 damage a gun, a shot a second, 1000 m/s).
func _arm(ship: Ship) -> void:
	for g in ship.guns.list():
		if g.speed == 0.0:
			g.damage = 10.0
			g.cooldown = 1.0
			g.speed = 1000.0
			g.bolt_radius = 1.0


func _turret(console_name := "Turret1") -> TurretCapability:
	return (hyperion.get_node("Consoles/" + console_name) as Console).get_capability(TurretCapability) as TurretCapability


## A point [param local] in [param t]'s own frame (its up is +Y, it faces +Z).
func _in_front_of(t: Turret, local := Vector3(0, 300, 2500)) -> Vector3:
	return t.global_transform * local


# The gimbal -----------------------------------------------------------------

func test_it_turns_toward_a_point_at_its_rates() -> void:
	var t := _turret().turret()
	var point := t.global_transform * Vector3(2000, 0, 0)  # 90 degrees round.
	t.aim_at(point, 1.0)
	assert_almost_eq(rad_to_deg(t.traverse), t.traverse_speed_deg, 0.01, "a second at its rate")
	for i in 5:
		t.aim_at(point, 1.0)
	assert_almost_eq(rad_to_deg(t.traverse), 90.0, 0.01, "then holds on it")
	assert_lt(t.gun_axis().angle_to(point - t.global_position), deg_to_rad(1.0))


func test_it_turns_the_short_way_round_and_stays_wrapped() -> void:
	var t := _turret().turret()
	var behind := t.global_transform * Vector3(-100, 0, -2000)  # Just past straight behind, to its left.
	for i in 20:
		t.aim_at(behind, 1.0)
	assert_lt(t.gun_axis().angle_to(behind - t.gun_axis_origin()), deg_to_rad(1.0), "on it")
	assert_between(t.traverse, -PI, PI, "kept within one turn")


func test_gunners_engage_no_farther_than_their_doctrine_allows() -> void:
	var cap := _turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	(cap.get_parent() as Console).take(gunner)
	var enemy := _ship(&"b5:aurora_starfury", narn, _in_front_of(cap.turret(), Vector3(0, 300, 3000)))
	hyperion.detected_ships.append(enemy)  # Another side: known once detected.
	assert_eq(TurretCapability.pick_target(gunner, cap.turret()), enemy, "3 km: in range")
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.intercept_range = 2000.0
	assert_null(TurretCapability.pick_target(gunner, cap.turret()), "past its doctrine's 2 km")


func test_elevation_stays_in_its_limits() -> void:
	var t := _turret().turret()
	var below := t.global_transform * Vector3(0, -2000, 500)
	assert_false(t.can_reach(below), "under its base plane")
	for i in 10:
		t.aim_at(below, 1.0)
	assert_almost_eq(t.elevation, deg_to_rad(t.min_elevation_deg), 0.0001)
	var above := t.global_transform * Vector3(0, 20000, 100)
	for i in 10:
		t.aim_at(above, 1.0)
	assert_almost_eq(t.elevation, deg_to_rad(t.max_elevation_deg), 0.0001)


func test_a_player_turns_it_with_rates() -> void:
	var t := _turret().turret()
	t.turn(Vector2(1, 0.5), 1.0)
	assert_almost_eq(rad_to_deg(t.traverse), t.traverse_speed_deg, 0.01)
	assert_almost_eq(rad_to_deg(t.elevation), t.elevation_speed_deg * 0.5, 0.01)


# Guns ------------------------------------------------------------------------

func test_fire_events_name_turret_guns_by_their_place_in_the_ship() -> void:
	var guns := hyperion.guns.list()
	assert_eq(guns.size(), 40, "four guns in each of ten turrets")
	var gun := _turret().turret().guns()[2]
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, hyperion)
	shot.gun_index = hyperion.guns.index_of(gun)
	assert_eq(ShotField._gun_of(shot), gun, "a client finds the same gun")


func test_the_starfurys_gun_indices_are_unchanged() -> void:
	var starfury := _ship(&"b5:aurora_starfury", ea, Vector3(0, 0, 50000))
	for g in starfury.guns.list():
		assert_eq(starfury.guns.index_of(g), g.get_index(), "direct children keep their index")


func test_a_turret_console_views_through_its_turrets_camera() -> void:
	for i in range(1, 11):
		var cap := _turret("Turret%d" % i)
		var console := cap.get_parent() as Console
		assert_not_null(cap.turret().camera, "Turret%d's turret has a camera" % i)
		assert_eq(console.camera, cap.turret().camera, "a player gunning it looks through it")


func test_each_turret_has_a_console_of_its_own() -> void:
	var turrets := {}
	for i in range(1, 11):
		var cap := _turret("Turret%d" % i)
		assert_not_null(cap.turret(), "Turret%d drives a turret" % i)
		turrets[cap.turret()] = true
	assert_eq(turrets.size(), 10, "ten different turrets")


# Gunners -----------------------------------------------------------------------

func test_no_gunner_no_turning_and_no_fire() -> void:
	var cap := _turret()
	var enemy := _ship(&"b5:aurora_starfury", narn, _in_front_of(cap.turret()))
	cap._rollback_tick(1.0 / 60.0, 1000, true)
	assert_eq(cap.turret().traverse, 0.0)
	assert_false(cap.npc_wants_fire())
	assert_null(cap.target())
	enemy.free()


func test_an_npc_gunner_aims_at_a_hostile_fires_and_hits() -> void:
	var cap := _turret()
	var t := cap.turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq((cap.get_parent() as Console).take(gunner), "")
	var enemy := _ship(&"b5:aurora_starfury", narn, _in_front_of(t, Vector3(400, 200, 2000)))
	gunner.current_ship.detected_ships.append(enemy)
	var gun := t.guns()[0]
	watch_signals(gun)
	var before := enemy.health
	await Ticks.run(600, 1000, 4)  # 10 s.
	assert_gt(get_signal_emit_count(gun, "fired"), 0, "it got its guns on and fired")
	assert_true(not is_instance_valid(enemy) or enemy.health < before, "and hit")


func test_an_idle_gunner_looks_once_a_second_not_every_tick() -> void:
	# Looking goes through every ship its side sees: 24 Raider carriers' idle
	# gunners took 17 ms of each tick (#60).
	var cap := _turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	(cap.get_parent() as Console).take(gunner)
	var tick := 1000
	for i in 2 * TurretCapability.THINK_TICKS:  # Nobody about; past its shorter first wait.
		cap._rollback_tick(Ticks.DT, tick, true)
		tick += 1
	var looked_at := []
	for round_no in 2:
		var enemy := _ship(&"b5:aurora_starfury", narn, _in_front_of(cap.turret(), Vector3(400, 200, 2000)))
		hyperion.detected_ships.assign([enemy])
		while cap.target() == null and tick < 2000:
			cap._rollback_tick(Ticks.DT, tick, true)
			tick += 1
		looked_at.append(tick - 1)
		assert_eq(cap.target(), enemy)
		if round_no == 0:
			# Its target gone, it looks for another at once, then waits again.
			enemy.free()
			hyperion.detected_ships.clear()
			cap._rollback_tick(Ticks.DT, tick, true)
			tick += 1
	assert_eq(looked_at[1] - looked_at[0], TurretCapability.THINK_TICKS + 1)


func test_a_gunner_whose_target_dies_takes_the_next_at_once() -> void:
	var cap := _turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	(cap.get_parent() as Console).take(gunner)
	var near := _ship(&"b5:aurora_starfury", narn, _in_front_of(cap.turret(), Vector3(400, 200, 2000)))
	var far := _ship(&"b5:aurora_starfury", narn, _in_front_of(cap.turret(), Vector3(-400, 200, 2500)))
	hyperion.detected_ships.assign([near, far])
	cap._rollback_tick(Ticks.DT, 1000, true)
	assert_eq(cap.target(), near, "just seated, it looks at once")
	hyperion.detected_ships.assign([far])
	near.free()
	cap._rollback_tick(Ticks.DT, 1001, true)
	assert_eq(cap.target(), far)


func test_npc_gunners_leave_friends_and_neutrals_alone() -> void:
	var cap := _turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	(cap.get_parent() as Console).take(gunner)
	var friend := _ship(&"b5:aurora_starfury", ea, _in_front_of(cap.turret()))
	var neutral := _ship(&"b5:aurora_starfury", galaxy.factions.create("Drazi"), _in_front_of(cap.turret(), Vector3(0, 300, 1500)))
	hyperion.detected_ships.append_array([friend, neutral])
	assert_null(TurretCapability.pick_target(gunner, cap.turret()))


func test_in_an_arena_a_wing_pilot_at_a_turret_fires_on_the_other_wings() -> void:
	# The arena rule (Hostility.hostile_to) is by pilot, as wings are no
	# factions: a pilot of carrier 7's Zeta Wing gunning on its own side's
	# capital ship fights its Alpha Wing, as they would from their own fighter.
	var cap := _turret()
	var gunner := hyperion.spawn_crew(Character.pilot_data("Gunner", ea.faction_id, 0, galaxy.ids.next_pilot()))
	gunner.wing_carrier_id = 7
	gunner.wing = "Zeta Wing"
	(cap.get_parent() as Console).take(gunner)
	var rival := _ship(&"b5:aurora_starfury", ea, _in_front_of(cap.turret()))
	var rival_pilot := rival.spawn_crew(Character.pilot_data("Rival", ea.faction_id, 0, galaxy.ids.next_pilot()))
	rival_pilot.wing_carrier_id = 7
	rival_pilot.wing = "Alpha Wing"
	assert_null(TurretCapability.pick_target(gunner, cap.turret()), "outside an arena, one side")
	system.arena = true
	assert_eq(TurretCapability.pick_target(gunner, cap.turret()), rival, "in an arena, another wing")
