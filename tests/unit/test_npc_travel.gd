extends GutTest
## NPC hyperspace travel, slice 1 (owner-approved plan, 2026-12-14): a pilot
## given a TRAVEL order flies to a point outside its system's gate, asks the gate
## to open (waiting and asking again while it recharges) and waits for the
## vortex. The travel tree picks its leg from where the ship is, since a jump
## makes a new character (ZoneTransfer) that remembers nothing.

const Ticks := preload("res://tests/unit/ticks.gd")
const TRAVEL_TREE := "res://ai/trees/travel.tres"
const GATE_TREE := "res://ai/trees/leave_by_gate.tres"

var galaxy: Galaxy
var system: System
var gate: SpaceObject
var drive: JumpDrive
var b5: Faction
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	b5 = galaxy.factions.create("Babylon 5")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Origin"
	galaxy.zones.add_system(system)
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "Elsewhere"
	galaxy.zones.add_system(elsewhere)
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))
	gate = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	gate.name = "Gate"
	system.add_object(gate)
	drive = gate.get_component(JumpDrive)


func after_each() -> void:
	NetworkTime._tick = _saved_tick  # netfox doesn't run in tests: the tasks read this one.


## An NPC at the controls of a Starfury at [param at] in [param where].
func _npc(at: Vector3, where: System = null) -> Character:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.name = "Traveller"
	fighter.faction_id = b5.faction_id
	(where if where else system).add_ship(fighter)
	fighter.place(Transform3D(Basis(), at))
	var pilot := fighter.spawn_crew(Character.pilot_data("Navigator", b5.faction_id, 1, galaxy.ids.next_pilot()))
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot), "at the helm")
	return pilot


func _travel(pilot: Character, destination: String, params := {}) -> Objective:
	var p := params.duplicate()
	p["destination"] = destination
	return galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, b5.faction_id, p,
			"Travel to " + destination)


## Runs [param count] ticks from [param tick] in small batches, keeping
## NetworkTime.tick in step (the travel tasks read it, as the server's do).
func _run(count: int, tick: int, per_frame := 4) -> int:
	var batch := 20
	var done := 0
	while done < count:
		NetworkTime._tick = tick + done
		await Ticks.run(batch, tick + done, per_frame)
		done += batch
	NetworkTime._tick = tick + done
	return tick + done


func _vortex_open(tick: int) -> bool:
	var point := drive.jump_point()
	return point != null and (point.get_component(VortexTimeline) as VortexTimeline).is_open(tick)


# The order ------------------------------------------------------------------

func test_travel_is_a_new_type_at_the_end() -> void:
	# Types are sent as numbers, so a new one goes last.
	assert_gt(Objective.Type.TRAVEL, Objective.Type.MAN_CONSOLE)


func test_a_pilot_can_take_a_travel_order() -> void:
	var pilot := _npc(Vector3(0, 0, 20000))
	var order := _travel(pilot, "Elsewhere")
	assert_true(CrewOrders.can_do(pilot, order))
	assert_eq(NpcTravel.order_for(pilot, galaxy), order, "an assigned travel order is taken")
	assert_has(order.claims, pilot.pilot_id)


func test_a_travel_order_comes_before_a_patrol_already_held() -> void:
	var pilot := _npc(Vector3(0, 0, 20000))
	var patrol := galaxy.state.objectives.post(Objective.Type.PATROL, 0, b5.faction_id, 1, {}, "Patrol")
	galaxy.state.objectives.claim(patrol.id, pilot.pilot_id, b5, galaxy.factions)
	var order := _travel(pilot, "Elsewhere")
	assert_eq(NpcTravel.order_for(pilot, galaxy), order)
	assert_does_not_have(patrol.claims, pilot.pilot_id, "the patrol is let go")


# Where it goes --------------------------------------------------------------

func test_the_approach_point_is_two_km_outside_the_mouth() -> void:
	var mouth := (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()
	var point := NpcTravel.approach_point(gate)
	var local := mouth.affine_inverse() * point
	assert_almost_eq(local, Vector3(0, 0, NpcTravel.APPROACH_DISTANCE), Vector3.ONE * 0.5,
			"on the mouth's axis, outside (the cone runs along -Z)")
	assert_gt(point.distance_to(gate.global_position), mouth.origin.distance_to(gate.global_position),
			"farther from the gate than the mouth")


func test_the_gate_is_the_one_named_else_the_systems() -> void:
	var other: SpaceObject = Content.instantiate(&"b5:jump_gate")
	other.ship_id = galaxy.ids.next_ship()
	system.add_object(other)
	other.place(Transform3D(Basis(), Vector3(0, 0, 200000)))
	var pilot := _npc(Vector3(0, 0, 20000))
	assert_eq(NpcTravel.gate_for(pilot.current_ship, 0), gate, "the nearest")
	assert_eq(NpcTravel.gate_for(pilot.current_ship, other.ship_id), other, "via_gate_id")


func test_the_leg_is_worked_out_from_where_the_ship_is() -> void:
	var pilot := _npc(Vector3(0, 0, 20000))
	assert_eq(NpcTravel.leg(pilot.current_ship, "Elsewhere", galaxy), NpcTravel.Leg.ORIGIN)
	assert_eq(NpcTravel.leg(pilot.current_ship, "Origin", galaxy), NpcTravel.Leg.DESTINATION)
	var drifter := _npc(Vector3.ZERO, galaxy.zones.hyperspace())
	assert_eq(NpcTravel.leg(drifter.current_ship, "Elsewhere", galaxy), NpcTravel.Leg.HYPERSPACE)


func test_the_travel_tree_tries_destination_then_hyperspace_then_origin() -> void:
	var tree: BehaviorTree = load(TRAVEL_TREE)
	assert_not_null(tree)
	var legs: BTTask = tree.root_task
	assert_true(legs is BTDynamicSelector, "re-picks the leg each tick")
	assert_eq(legs.get_child_count(), 4, "riding into a vortex (slice 2), then the three legs")
	assert_eq(legs.get_child(1).get_child(0).get_script(), preload("res://ai/tasks/travel/at_destination.gd"))
	assert_eq(legs.get_child(2).get_child(0).get_script(), preload("res://ai/tasks/travel/in_hyperspace.gd"))
	assert_eq((legs.get_child(3) as BTSubtree).subtree.resource_path, GATE_TREE)


func test_leaving_by_the_gate_approaches_gathers_asks_and_goes_in() -> void:
	var gate_leg: BTTask = (load(GATE_TREE) as BehaviorTree).root_task
	assert_true(gate_leg is BTSequence)
	assert_eq(gate_leg.get_child_count(), 5)
	assert_eq(gate_leg.get_child(0).get_script(), preload("res://ai/tasks/travel/fly_to_gate_approach.gd"))
	assert_eq(gate_leg.get_child(1).get_script(), preload("res://ai/tasks/travel/gather_escorts.gd"))
	assert_eq(gate_leg.get_child(3).get_script(), preload("res://ai/tasks/travel/await_vortex.gd"))
	assert_eq(gate_leg.get_child(4).get_script(), preload("res://ai/tasks/travel/enter_vortex.gd"))
	# Recharging: asked again, but no more than every 2 s (not every tick).
	var retry: BTTask = gate_leg.get_child(2)
	assert_true(retry is BTRepeatUntilSuccess)
	var cooldown := retry.get_child(0) as BTCooldown
	assert_not_null(cooldown)
	assert_eq(cooldown.duration, 2.0)
	assert_true(cooldown.trigger_on_failure, "a refusal starts the wait")
	assert_eq(cooldown.get_child(0).get_script(), preload("res://ai/tasks/travel/request_jump.gd"))


func test_the_pilot_tree_fights_then_travels_then_flies_orders() -> void:
	var tree: BehaviorTree = load("res://ai/roles/pilot.tres")
	var act: BTTask = tree.root_task.get_child(1)
	assert_true(act is BTDynamicSelector, "a fight still interrupts travel")
	assert_eq(act.get_child_count(), 9, "clear of the bay, fight, travel, hyperspace patrol, reinforce, orders, to its post, off beacons, keep station")
	var travel: BTTask = act.get_child(2)
	assert_eq(travel.get_child(0).get_script(), preload("res://ai/tasks/travel/has_travel_order.gd"))
	assert_true(travel.get_child(1) is BTSubtree)
	assert_eq((travel.get_child(1) as BTSubtree).subtree.resource_path, TRAVEL_TREE)


# Flying it ------------------------------------------------------------------

func test_at_its_destination_the_order_is_done() -> void:
	var pilot := _npc(Vector3(0, 0, 20000))
	var order := _travel(pilot, "Origin")
	await _run(480, 100)  # Thinks after 1 s (60 frames).
	assert_eq(order.state, Objective.State.COMPLETED)
	assert_null(galaxy.state.objectives.get_objective(order.id))


func test_an_npc_flies_to_the_approach_point_and_the_gate_opens() -> void:
	var approach := NpcTravel.approach_point(gate)
	var pilot := _npc(approach + Vector3(0, 800, 1200))
	var ship := pilot.current_ship
	var order := _travel(pilot, "Elsewhere")
	var tick := 100
	var opened_at := -1
	while tick < 100 + 60 * 90 and not _vortex_open(tick):
		tick = await _run(60, tick)
		if opened_at < 0 and drive.target == TimedEffect.Target.OPEN:
			opened_at = tick
			assert_lt(ship.global_position.distance_to(approach), 300.0, "asked from the approach point")
			assert_lt(ship.linear_velocity.length(), 15.0, "settled")
	assert_true(_vortex_open(tick), "the gate's vortex is open")
	assert_lt(ship.global_position.distance_to(approach), 300.0, "holding at the approach point")
	assert_eq(order.state, Objective.State.FILLED, "still travelling: it goes in next (test_npc_vortex_entry.gd)")


func test_it_waits_and_asks_again_while_the_gate_recharges() -> void:
	var approach := NpcTravel.approach_point(gate)
	var pilot := _npc(approach)
	assert_true(drive.open(0))
	assert_true(drive.close(1))
	var tick := 1 + drive.recharge_ticks() - 900  # Ready 15 s after we start.
	var ready_at := tick + drive.recharge_left(tick)
	assert_gt(ready_at, tick)
	_travel(pilot, "Elsewhere")
	tick = await _run(240, tick)
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "refused while recharging")
	while tick < ready_at + 60 * 30 and drive.target != TimedEffect.Target.OPEN:
		tick = await _run(60, tick)
	assert_eq(drive.target, TimedEffect.Target.OPEN, "asked again once recharged")
	assert_gte(drive.since_tick, ready_at)
	assert_lt(pilot.current_ship.global_position.distance_to(approach), 300.0, "waited at the approach point")


func test_a_second_order_by_another_gate_goes_there() -> void:
	var other: SpaceObject = Content.instantiate(&"b5:jump_gate")
	other.ship_id = galaxy.ids.next_ship()
	other.name = "Far Gate"
	system.add_object(other)
	other.place(Transform3D(Basis(), Vector3(30000, 0, 0)))
	var pilot := _npc(NpcTravel.approach_point(gate))
	var first := _travel(pilot, "Elsewhere")
	var tick := await _run(480, 100)
	galaxy.state.objectives.cancel(first.id)
	_travel(pilot, "Elsewhere", {"via_gate_id": other.ship_id})
	await _run(480, tick)
	assert_almost_eq(pilot.ai_pilot.current_target(), NpcTravel.approach_point(other), Vector3.ONE,
			"flying to the gate the new order names, not the last one")


func test_a_fight_interrupts_travel_and_travel_resumes() -> void:
	# Why the pilot's act node is dynamic: a RUNNING travel leg still lets it
	# look for a fight, and it goes back to the gate afterwards.
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.intercept_range = 5000.0
	system.arena = true  # Wings of one air group fight here, known without sensors.
	var approach := NpcTravel.approach_point(gate)
	var pilot := _npc(approach + Vector3(0, 0, 4000))
	var groups: AirGroups = galaxy.state.air_groups
	groups.add(7, "Zeta Wing", pilot.pilot_id)
	groups.tag(pilot)
	_travel(pilot, "Elsewhere")
	var tick := await _run(480, 100)
	assert_false(pilot.ai_pilot.is_engaging(), "nobody to fight yet: travelling")
	assert_true(pilot.ai_pilot.has_orders(), "on its way to the gate")
	var enemy: Ship = Content.instantiate(&"b5:aurora_starfury")
	enemy.ship_id = galaxy.ids.next_ship()
	enemy.faction_id = b5.faction_id
	system.add_ship(enemy)
	var rival := enemy.spawn_crew(Character.pilot_data("Alpha 1", b5.faction_id, 0, galaxy.ids.next_pilot()))
	groups.add(7, "Alpha Wing", rival.pilot_id)
	groups.tag(rival)
	enemy.place(Transform3D(Basis(), pilot.current_ship.global_position + Vector3(0, 0, -1500)))
	var looked_until := tick + 1200  # Its fight check waits on a 0.5 s (real-time) Cooldown.
	while tick < looked_until and pilot.ai_pilot.engaged_target() != enemy:
		tick = await _run(20, tick)
	assert_eq(pilot.ai_pilot.engaged_target(), enemy, "it fights while travelling")
	enemy.queue_free()
	while tick < 100 + 60 * 120 and not _vortex_open(tick):
		tick = await _run(60, tick)
	assert_false(pilot.ai_pilot.is_engaging())
	assert_true(_vortex_open(tick), "back to the gate, which opened")
	assert_lt(pilot.current_ship.global_position.distance_to(approach), 300.0)


func test_it_holds_by_a_gate_on_rails_and_the_gate_opens() -> void:
	# Ran's gate rides beside Babylon 5 at about 2.76 km/s: the approach point
	# moves with it (AiPilot anchored to the gate).
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(world)
	world.scenario_id = &"b5:sandbox"
	assert_true(world.start_new_world())
	var ran := world.zones.system_for_content(&"b5:ran")
	var moving: SpaceObject = null
	for o in ran.get_objects():
		if o.get_component(JumpGateControl) and not o is Ship:
			moving = o
	assert_not_null(moving, "Ran has a gate")
	if moving == null:
		return
	var tick := 100
	NetworkTime._tick = tick
	await Ticks.run(2, tick)
	tick += 2
	var velocity := NpcTravel.gate_velocity(moving)
	assert_gt(velocity.length(), 1000.0, "on rails")
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = world.ids.next_ship()
	fighter.name = "Traveller"
	ran.add_ship(fighter)
	fighter.place(Transform3D(Basis(), NpcTravel.approach_point(moving) + Vector3(0, 600, 0)))
	fighter.linear_velocity = velocity
	var pilot := fighter.spawn_crew(Character.pilot_data("Navigator", 0, 1, world.ids.next_pilot()))
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot))
	world.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, 0, {"destination": "Sol"}, "To Sol")
	var moving_drive := moving.get_component(JumpDrive) as JumpDrive
	var open := false
	while tick < 100 + 60 * 90 and not open:
		NetworkTime._tick = tick
		await Ticks.run(20, tick, 4)
		tick += 20
		var point := moving_drive.jump_point()
		open = point != null and (point.get_component(VortexTimeline) as VortexTimeline).is_open(tick)
	assert_true(open, "the moving gate's vortex is open")
	assert_lt(fighter.global_position.distance_to(NpcTravel.approach_point(moving)), 300.0,
			"holding at the moving approach point")
	assert_lt((fighter.linear_velocity - NpcTravel.gate_velocity(moving)).length(), 15.0, "keeping up with it")


# Testing by hand ------------------------------------------------------------

func test_the_host_command_gives_an_npc_a_travel_order() -> void:
	var pilot := _npc(Vector3(0, 0, 20000))
	var commands := TravelCommands.new(galaxy)
	assert_true(commands.npc_travel("Traveller", "Elsewhere"))
	var orders := galaxy.state.objectives.assigned_to(pilot.pilot_id)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].type, Objective.Type.TRAVEL)
	assert_eq(orders[0].params.get("destination"), "Elsewhere")
	assert_false(commands.npc_travel("No Such Ship", "Elsewhere"))
	assert_false(commands.npc_travel("Traveller", "No Such System"))
