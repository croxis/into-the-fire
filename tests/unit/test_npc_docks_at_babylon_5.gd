extends GutTest
## An NPC told to come home to Babylon 5 in Ran (on rails at 2.26 km/s, its bay
## turning) flies all the way into the bay and is taken in. Its bay is only
## 2.8 m deep along the way in: a pilot that stopped short of it (found
## 2026-12-13) never docked, lost its clearance and held up the queue.

const Ticks := preload("res://tests/unit/ticks.gd")


func test_a_recalled_pilot_docks() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:pvp"  # Ran, without waves.
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: Ship = null
	for o in ran.get_objects():
		if o.name == "Babylon 5":
			b5 = o as Ship
	assert_not_null(b5, "Babylon 5 is in Ran")
	if b5 == null:
		return
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.faction_id = b5.faction_id
	ran.add_ship(fighter)
	fighter.faction = b5.faction
	# One of Babylon 5's own Starfuries, out: its cobra bays start full and turn
	# visitors away (hangars #44).
	var cobra := b5.get_component(ShipStorage) as ShipStorage
	cobra.take(cobra.stored()[0])
	cobra.launched(fighter)
	await Ticks.run(2, 0)
	var pilot := fighter.spawn_crew(Character.pilot_data("Homebound", b5.faction_id, 1, galaxy.ids.next_pilot()))
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	var lane := b5.deck.request_dock(fighter)
	assert_not_null(lane, "cleared")
	var way := BayApproach.to(b5, fighter.global_position, lane)
	var outward := (way[0] - way[1]).normalized()
	fighter.place(Transform3D(Basis.looking_at(-outward), way[1] + outward * 200.0))
	fighter.linear_velocity = b5.motion_velocity() - outward * 15.0
	pilot.ai_pilot.dock(b5, fighter.global_position, lane)
	(pilot.ai_pilot._manoeuvre as BayDocking).stage = BayDocking.Stage.IN  # On the way in.
	var tick := 2
	while is_instance_valid(fighter) and not fighter.is_queued_for_deletion() and tick < 60 * 60:
		await Ticks.run(30, tick, 10)
		tick += 30
	assert_true(not is_instance_valid(fighter) or fighter.is_queued_for_deletion(), "docked")
	assert_eq(b5.get_crew().filter(func(c: Character) -> bool: return c.name == &"Homebound").size(), 1,
			"its pilot is aboard")
