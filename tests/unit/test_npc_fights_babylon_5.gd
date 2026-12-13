extends GutTest
## An NPC Raider fighting Babylon 5 in Ran (on rails, 2.8 km/s) keeps up with
## it at its standoff and keeps hitting it. Its guns once had no bolt speed and
## pointed aft, so Raiders gathered round the station and never fired (found
## 2026-12-13).

const Ticks := preload("res://tests/unit/ticks.gd")


func test_a_raider_stands_off_and_keeps_hitting_the_station() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:pve"
	assert_true(galaxy.start_new_world())
	galaxy.waves.next_wave_tick = 1 << 40  # No waves: this fight only.
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: Ship = null
	for o in ran.get_objects():
		if o.name == "Babylon 5":
			b5 = o as Ship
	assert_not_null(b5, "Babylon 5 is in Ran")
	if b5 == null:
		return
	var raider: Ship = Content.instantiate(&"b5:raider_fighter")
	ran.add_ship(raider)
	await Ticks.run(2, 0)
	assert_gt(b5.motion_velocity().length(), 1000.0, "it rides its orbit")
	var pilot := raider.spawn_crew(Character.pilot_data("Raider", 0, 1, galaxy.ids.next_pilot()))
	(raider.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	# Ahead of the station on its orbit, at the standoff.
	var ahead := b5.motion_velocity().normalized()
	var standoff := AiPilot.STANDOFF + AiPilot.reach_of(b5)
	raider.place(Transform3D(Basis.looking_at(-ahead), b5.global_position + ahead * standoff))
	raider.linear_velocity = b5.motion_velocity()
	var full := b5.health
	var tick := 2
	for i in 20:
		pilot.ai_pilot.engage(b5)
		await Ticks.run(60, tick, 10)
		tick += 60
		if i == 9:
			gut.p("10 s: hull %d" % b5.health)
			full = b5.health
	var drift := (raider.linear_velocity - b5.motion_velocity()).length()
	gut.p("20 s: hull %d, %.0f m off, %.0f m/s past it" % [b5.health, raider.global_position.distance_to(b5.global_position), drift])
	assert_lt(drift, 50.0, "it keeps up with the station")
	assert_almost_eq(raider.global_position.distance_to(b5.global_position), standoff, 300.0, "at its standoff")
	assert_lt(b5.health, full, "still hitting it after 10 s")
