extends GutTest
## NPC pilots fight on their own (Engagement): the nearest ship hostile to
## them that their side sees (here mostly an arena: another wing of their
## carrier's air group, Hostility.hostile_to), within their doctrine's intercept_range,
## never while retreating; the AI pilot aims where its bolts will meet the
## target and pulls the trigger the players' way, so its shots are fire events
## and the server decides hits.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var b5: Faction
var narn: Faction

## The carrier whose air group the test's wings are (an ID: hostility only
## compares it).
const CARRIER := 7


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.intercept_range = 5000.0
	b5.doctrine.retreat_when_hull_percent = 0.25
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "arena"
	system.arena = true
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction, at := Vector3.ZERO) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	# Placed before it enters: its static hull pieces (a Hyperion's) stay where
	# they entered until a physics frame, and would block the line of fire.
	ship.transform = Transform3D(Basis(), at)
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	ship.place(Transform3D(Basis(), at))
	return ship


## A Zeta Wing NPC at the controls of a Starfury at [param at] (launched from a
## carrier, the way NPCs reach a fighter), nose along -z.
func _npc_fighter(at: Vector3) -> Character:
	var carrier := _ship(&"b5:hyperion", b5, Vector3(0, 0, -60000))
	var pilot := carrier.spawn_crew(Character.pilot_data("Zeta 1", b5.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]  # The only other ship yet.
	fighter.place(Transform3D(Basis(), at))
	return _in_wing(fighter.get_crew()[0], "Zeta Wing")


## [param pilot], put in [param wing] of CARRIER's air group.
func _in_wing(pilot: Character, wing: String) -> Character:
	galaxy.state.air_groups.add(CARRIER, wing, pilot.pilot_id)
	galaxy.state.air_groups.tag(pilot)
	return pilot


## A Starfury of [param faction] at [param at], its pilot in [param wing].
func _fighter(wing: String, at: Vector3, faction: Faction = b5) -> Ship:
	var ship := _ship(&"b5:aurora_starfury", faction, at)
	_in_wing(ship.spawn_crew(Character.pilot_data("P", faction.faction_id, 0, galaxy.ids.next_pilot())), wing)
	return ship


## A rival: an Alpha Wing fighter, hostile to Zeta Wing in the arena.
func _rival(at: Vector3) -> Ship:
	return _fighter("Alpha Wing", at)


## A wingman: a Zeta Wing fighter.
func _wingman(at: Vector3) -> Ship:
	return _fighter("Zeta Wing", at)


# Aiming ----------------------------------------------------------------------

func test_a_still_target_is_aimed_at_directly() -> void:
	var lead := GunAim.lead_point(Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -1000), Vector3.ZERO, 765.0)
	assert_almost_eq(lead, Vector3(0, 0, -1000), Vector3.ONE * 0.001)


func test_a_crossing_target_is_led_so_the_bolt_meets_it() -> void:
	var at := Vector3(0, 0, -1000)
	var v := Vector3(100, 0, 0)
	var lead := GunAim.lead_point(Vector3.ZERO, Vector3.ZERO, at, v, 765.0)
	var t := lead.length() / 765.0  # The bolt's flight to the lead point...
	assert_almost_eq(lead, at + v * t, Vector3.ONE * 0.01, "...is the target's flight there")
	assert_gt(lead.x, 0.0, "ahead of it")


func test_the_shooters_own_velocity_is_in_the_bolt() -> void:
	# Both flying the same way at the same speed: no lead, as bolts carry it.
	var lead := GunAim.lead_point(Vector3.ZERO, Vector3(200, 0, 0), Vector3(0, 0, -1000),
			Vector3(200, 0, 0), 765.0)
	assert_almost_eq(lead, Vector3(0, 0, -1000), Vector3.ONE * 0.01)


func test_an_uncatchable_target_is_aimed_at_where_it_is() -> void:
	var lead := GunAim.lead_point(Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -1000),
			Vector3(0, 0, -2000), 765.0)
	assert_eq(lead, Vector3(0, 0, -1000))


# Choosing a target -------------------------------------------------------------

func test_the_nearest_hostile_its_side_sees_in_range_is_picked() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var near := _rival(Vector3(0, 0, -2000))
	var far := _rival(Vector3(0, 0, -4000))
	me.current_ship.detected_ships.append_array([far, near])
	assert_eq(Engagement.pick_target(me), near)


func test_arena_enemies_are_known_without_sensors_but_only_fought_in_range() -> void:
	# The arena's wings are one side, and a side knows all its own ships (fog of
	# war): intercept_range, not detection, decides.
	var me := _npc_fighter(Vector3.ZERO)
	var undetected := _rival(Vector3(0, 0, -3000))
	assert_eq(Engagement.pick_target(me), undetected)
	undetected.place(Transform3D(Basis(), Vector3(0, 0, -6000)))
	assert_null(Engagement.pick_target(me), "past 5 km")


func test_in_an_arena_npcs_fight_the_other_wings_of_their_air_group() -> void:
	# PvP (owner, 2026-12-16): wings are a carrier's air group, all in Babylon
	# 5's faction, and the arena rule holds for NPC pilots too.
	var me := _npc_fighter(Vector3.ZERO)
	var rival := _rival(Vector3(0, 0, -3000))
	_wingman(Vector3(0, 0, -1000))
	assert_eq(Engagement.pick_target(me), rival, "Alpha Wing, not my wingman nearer")
	system.arena = false
	assert_null(Engagement.pick_target(me), "outside an arena, one side")


func test_out_of_range_friendly_and_neutral_ships_are_not() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var far := _rival(Vector3(0, 0, -6000))  # Past 5 km.
	var wingman := _wingman(Vector3(0, 0, -1000))
	var station := _ship(&"b5:hyperion", b5, Vector3(0, 0, -3000))  # B5: in no wing, neutral to all.
	var narn_ship := _ship(&"b5:aurora_starfury", narn, Vector3(0, 0, -1000))  # No relations yet.
	me.current_ship.detected_ships.append_array([far, wingman, station, narn_ship])
	assert_null(Engagement.pick_target(me))


func test_what_another_ship_of_the_side_sees_counts() -> void:
	# A covert faction's ship is known to the side only through detections, so
	# a wingman's sensors are what bring it into this pilot's picture.
	var covert := galaxy.factions.create("Black Omega", true, false, b5)
	covert.excluded_from_picture = true
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _fighter("Delta Wing", Vector3(0, 0, -2000), covert)
	var picket := _wingman(Vector3(0, 0, -1500))
	assert_null(Engagement.pick_target(me))
	picket.detected_ships.append(enemy)
	assert_eq(Engagement.pick_target(me), enemy, "the side's shared picture")


func test_it_keeps_its_target_over_a_nearer_one() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var first := _rival(Vector3(0, 0, -3000))
	var nearer := _rival(Vector3(0, 0, -1000))
	me.current_ship.detected_ships.append_array([first, nearer])
	assert_eq(Engagement.pick_target(me, first), first, "no flipping between two")


func test_no_fight_while_retreating_or_without_doctrine() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	me.current_ship.detected_ships.append(_rival(Vector3(0, 0, -1000)))
	me.current_ship.health = int(me.current_ship.max_health * 0.2)
	assert_null(Engagement.pick_target(me), "hull under 25%: survival first")
	me.current_ship.health = me.current_ship.max_health
	b5.doctrine = null
	assert_null(Engagement.pick_target(me), "no doctrine: engages nothing on its own")


func test_think_engages_and_breaks_off() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, -1000))
	me.current_ship.detected_ships.append(enemy)
	assert_true(FightTree.think(me))
	assert_eq(me.ai_pilot.engaged_target(), enemy)
	enemy.place(Transform3D(Basis(), Vector3(0, 0, -6000)))
	assert_false(FightTree.think(me), "out of range")
	assert_null(me.ai_pilot.engaged_target())


func test_the_pilot_tree_fights_before_flying_orders() -> void:
	var tree: BehaviorTree = load("res://ai/roles/pilot.tres")
	var act: BTTask = tree.root_task.get_child(1)
	# Dynamic: it looks for a fight even while travel (a RUNNING branch) goes on.
	assert_true(act is BTDynamicSelector, "fight, else travel, else fly orders")
	assert_eq(act.get_child(0).get_script(), preload("res://ai/tasks/crew/clear_station_bay.gd"), "out of the bay first")
	var fight: BTTask = act.get_child(1)
	assert_true(fight is BTCooldown, "looked for twice a second, not every tick")
	assert_true(fight.get_child(0) is BTSubtree)
	assert_eq((fight.get_child(0) as BTSubtree).subtree.resource_path, FightTree.TREE)


func test_the_fight_tree_asks_why_not_before_it_engages() -> void:
	var tree: BehaviorTree = load(FightTree.TREE)
	var root: BTTask = tree.root_task
	assert_true(root is BTSelector, "a leader's orders, then fight, else stand down")
	assert_eq(root.get_child_count(), 3)
	assert_is(root.get_child(0), BTAlwaysFail, "a wing's leader gives its orders, and fights too (test_npc_wing_leaders.gd)")
	assert_eq(root.get_child(2).get_script(), preload("res://ai/tasks/crew/stand_down.gd"))
	var fight: BTTask = root.get_child(1)
	assert_true(fight is BTSequence)
	assert_eq(fight.get_child_count(), 5)
	assert_eq(fight.get_child(0).get_script(), preload("res://ai/tasks/crew/is_fighter.gd"))
	assert_eq(fight.get_child(1).get_script(), preload("res://ai/tasks/crew/has_doctrine.gd"))
	assert_true(fight.get_child(2) is BTInvert)
	assert_eq(fight.get_child(2).get_child(0).get_script(), preload("res://ai/tasks/crew/is_retreating.gd"))
	assert_true(fight.get_child(3) is BTInvert)
	assert_eq(fight.get_child(3).get_child(0).get_script(), preload("res://ai/tasks/crew/is_going_home.gd"))
	assert_eq(fight.get_child(4).get_script(), preload("res://ai/tasks/crew/engage_nearest_hostile.gd"))


func test_the_fight_tree_disengages_a_pilot_that_may_not_fight() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, -1000))
	me.current_ship.detected_ships.append(enemy)
	assert_true(FightTree.think(me))
	me.faction.doctrine.retreat_when_hull_percent = 0.5
	me.current_ship.health = int(me.current_ship.max_health * 0.25)
	assert_false(FightTree.think(me), "hull under the retreat line")
	assert_null(me.ai_pilot.engaged_target(), "it stood down")


# Firing ------------------------------------------------------------------------

func test_an_npc_fires_its_guns_the_players_way_and_hits() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var fighter := me.current_ship
	var enemy := _rival(Vector3(0, 0, -600))  # Dead ahead.
	var gun := fighter.get_node("Guns").get_child(0) as Gun
	watch_signals(gun)
	me.ai_pilot.engage(enemy)
	var before := enemy.health
	await Ticks.run(90, 1000, 3)
	assert_signal_emitted(gun, "fired", "through WeaponsCapability.trigger")
	assert_lt(enemy.health, before, "the server's ShotField decided a hit")


func test_a_covert_faction_is_fought_only_once_detected() -> void:
	# A faction kept out of the shared picture (FogOfWar) is unknown to the rest
	# of its side until their own sensors find it.
	var black_omega := galaxy.factions.create("Black Omega", true, false, b5)
	black_omega.excluded_from_picture = true
	var me := _npc_fighter(Vector3.ZERO)
	var covert := _fighter("Delta Wing", Vector3(0, 0, -1500), black_omega)
	assert_null(Engagement.pick_target(me), "not in the shared picture")
	me.current_ship.detected_ships.append(covert)
	assert_eq(Engagement.pick_target(me), covert, "seen by its own sensors")


func test_a_recalled_pilot_goes_home_instead_of_fighting() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	me.current_ship.detected_ships.append(_rival(Vector3(0, 0, -1000)))
	galaxy.state.objectives.assign(Objective.Type.DOCK, 99, me.pilot_id, b5.faction_id, {}, "Return")
	assert_null(Engagement.pick_target(me))


func test_targets_elsewhere_and_capital_ships_dont_fight() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var other: System = preload("res://systems/system_template.tscn").instantiate()
	other.name = "elsewhere"
	galaxy.zones.add_system(other)
	var away: Ship = Content.instantiate(&"b5:aurora_starfury")
	away.ship_id = galaxy.ids.next_ship()
	other.add_ship(away)
	away.faction_id = b5.faction_id
	_in_wing(away.spawn_crew(Character.pilot_data("P", b5.faction_id, 0, galaxy.ids.next_pilot())), "Alpha Wing")
	me.current_ship.detected_ships.append(away)
	assert_null(Engagement.pick_target(me), "another system")
	me.current_ship.is_capital = true
	me.current_ship.detected_ships.append(_rival(Vector3(0, 0, -1000)))
	assert_null(Engagement.pick_target(me), "capital ships wait for turrets")


func test_a_target_leaving_range_is_dropped() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var first := _rival(Vector3(0, 0, -6000))  # Past 5 km now.
	var near := _rival(Vector3(0, 0, -1000))
	me.current_ship.detected_ships.append_array([first, near])
	assert_eq(Engagement.pick_target(me, first), near)


func test_no_fire_through_a_wingman() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, -1200))
	_wingman(Vector3(0, 0, -600))  # In the line of fire.
	me.ai_pilot.engage(enemy)
	me.ai_pilot.steer(me.current_ship)
	assert_false(me.ai_pilot.wants_fire())


func test_no_fire_out_of_range() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, -(GunFight.FIRE_RANGE + 500.0)))
	me.ai_pilot.engage(enemy)
	me.ai_pilot.steer(me.current_ship)
	assert_false(me.ai_pilot.wants_fire())
	enemy.place(Transform3D(Basis(), Vector3(0, 0, -1000)))
	me.ai_pilot.steer(me.current_ship)
	assert_true(me.ai_pilot.wants_fire(), "in range, on target, clear: fire")


func test_a_destroyed_target_leaves_it_on_its_route() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, -1000))
	me.ai_pilot.fly_to(Vector3(5000, 0, 0))
	me.ai_pilot.engage(enemy)
	enemy.free()
	me.ai_pilot.steer(me.current_ship)
	assert_null(me.ai_pilot.engaged_target())
	assert_false(me.ai_pilot.wants_fire())
	assert_eq(me.ai_pilot.current_target(), Vector3(5000, 0, 0), "back to its orders")


func test_a_target_as_fast_as_the_bolt_is_still_led() -> void:
	# The equation's square term vanishes: the linear case.
	var lead := GunAim.lead_point(Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -1000),
			Vector3(0, 0, 765.0), 765.0)
	var t := lead.length() / 765.0
	assert_almost_eq(lead, Vector3(0, 0, -1000) + Vector3(0, 0, 765.0) * t, Vector3.ONE * 0.01)


func test_an_npc_closes_on_a_crossing_target_and_hits_it() -> void:
	# Open space, 3 km apart, the target crossing at 100 m/s: it has to turn,
	# close and lead to hit.
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(1500, 0, -3000))
	enemy.linear_velocity = Vector3(100, 0, 0)
	var gun := me.current_ship.get_node("Guns").get_child(0) as Gun
	watch_signals(gun)
	me.ai_pilot.engage(enemy)
	var before := enemy.health
	await Ticks.run(1200, 1000, 4)  # 20 s.
	assert_gt(get_signal_emit_count(gun, "fired"), 0, "it got its guns on")
	# Without the line of sight's turn fed forward its aim trailed by 2.5 degrees
	# (40 m at 1 km) and it never fired.
	assert_true(not is_instance_valid(enemy) or enemy.health < before, "and hit (or destroyed) it")


func test_a_downed_patrol_pilot_respawns_and_flies_out_again() -> void:
	# The arena's targets come back: a patrol fighter shot down respawns its
	# pilot aboard the nearest friendly carrier, still holding its patrol, and
	# it launches again (the crew tree's next think).
	var carrier := _ship(&"b5:hyperion", b5, Vector3(0, 0, -60000))
	carrier.is_capital = true
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, 99, carrier, 1, 20000.0)
	var pilot := carrier.spawn_crew(Character.pilot_data("Zeta 1", b5.faction_id, 0, galaxy.ids.next_pilot()))
	var id := pilot.pilot_id
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", id)  # Flies for this carrier.
	galaxy.state.air_groups.tag(pilot)
	assert_not_null(TakeOrders.claim(pilot, galaxy))
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	fighter.health = 0  # Shot down: Ship.destroy, crew to the nearest carrier.
	await get_tree().process_frame
	var back := galaxy.zones.character_by_pilot_id(id)
	assert_not_null(back, "the pilot lives on")
	assert_eq(back.current_ship, carrier, "aboard the carrier")
	assert_eq(galaxy.state.objectives.claimed_by(id).size(), 1, "still on the patrol")
	assert_eq(CrewOrders.launch_for_orders(back, galaxy), "", "and out again")
	assert_eq(system.get_ships().filter(func(s: Ship) -> bool: return s != carrier).size(), 1,
			"in a new fighter")


func test_no_fire_when_the_target_is_behind() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var enemy := _rival(Vector3(0, 0, 600))  # Behind.
	me.ai_pilot.engage(enemy)
	me.ai_pilot.steer(me.current_ship)
	assert_false(me.ai_pilot.wants_fire())


## The rule in full, asked of every ship seen: hostile, here, in range; the current one
## while it qualifies, else the nearest.
func _plain_nearest(me: Character, current: Ship) -> Ship:
	var best: Ship = null
	var from := me.current_ship.global_position
	for seen in Engagement.seen_by_side(me, galaxy):
		if not Hostility.hostile_to(me, seen, true) or System.find_for(seen) != system \
				or from.distance_to(seen.global_position) > b5.doctrine.intercept_range:
			continue
		if seen == current:
			return current
		if best == null or from.distance_to(seen.global_position) < from.distance_to(best.global_position):
			best = seen
	return best


func test_the_pick_is_the_plain_rules_wherever_the_ships_are() -> void:
	var me := _npc_fighter(Vector3.ZERO)
	var ships: Array[Ship] = []
	for i in 5:
		ships.append(_rival(Vector3(0, 0, -1000)))
		ships.append(_wingman(Vector3(0, 0, -1000)))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261227
	var kept := 0
	var none := 0
	for i in 200:
		for ship in ships:
			ship.place(Transform3D(Basis(), Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * rng.randf_range(500.0, 9000.0)))
		var current: Ship = [null, ships[0], ships[1], ships[2]][i % 4]
		var want := _plain_nearest(me, current)
		assert_eq(Engagement.nearest_hostile(me, current), want)
		kept += int(want != null and want == current)
		none += int(want == null)
	assert_gt(kept, 10, "some keep the one they had")
	assert_between(none, 1, 150, "some find none")
