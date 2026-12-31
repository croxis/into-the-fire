extends GutTest
## Hangars slice 4 (#47): Babylon 5's main hangar, 50 spaces for any small ship,
## empty at the start. Ships dock through the main bay (rotation/Main Docking Bay):
## Starfuries go to the cobra bays, every other small ship to the main hangar.
## Each hangar launches from its own bays: the cobra bays from their 28 arms,
## the main hangar from the main bay, which it shares with docking through deck
## control (one ship at a time, a rest after each).

const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction
var b5: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id


func _cobra() -> ShipStorage:
	return b5.get_node("CobraBayHangar") as ShipStorage


func _main() -> ShipStorage:
	return b5.get_node_or_null("MainHangar") as ShipStorage


func _bay() -> Area3D:
	return b5.get_node("rotation/Main Docking Bay") as Area3D


## A small ship of [param content_id] with one pilot, out in front of the station.
func _ship(content_id := SHUTTLE, side: Faction = null) -> Ship:
	side = side if side else aircrew
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.spawn_crew(Character.pilot_data("Pilot %d" % ship.ship_id, side.faction_id, 0,
			galaxy.ids.next_pilot()))
	ship.place(Transform3D(Basis(), Vector3(0, 0, -20000)))
	return ship


## [param ship] flies into the main bay, cleared and slow, and docks there.
func _dock_through_main_bay(ship: Ship) -> String:
	assert_eq(b5.deck.request_dock(ship), _bay(), "cleared for the main bay")
	var shape := _bay().get_child(0) as Node3D
	ship.place(Transform3D(Basis(), shape.global_position))
	ship.linear_velocity = b5.motion_velocity()
	return DockingPolicy.try_dock(b5, ship, _bay())


func _aboard(pilot_id: int) -> Character:
	for c in b5.get_crew():
		if c.pilot_id == pilot_id and not c.is_queued_for_deletion():
			return c
	return null


func _launched() -> Ship:
	for ship in system.get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			return ship
	return null


func test_babylon_5_has_a_main_hangar_of_50_for_any_small_ship_empty_at_the_start() -> void:
	var main := _main()
	assert_not_null(main)
	if main == null:
		return
	assert_eq(main.capacity, 50)
	assert_true(main.accepts.is_empty(), "any small ship")
	assert_eq(main.stored().size(), 0, "empty at the start")
	assert_eq(_cobra().stored().size(), 28, "the cobra bays as before")
	assert_eq(ShipStorage.all_of(b5), [_cobra(), main] as Array[ShipStorage], "cobra bays first")


func test_hangars_are_instances_of_the_ship_storage_scene() -> void:
	for hangar in ShipStorage.all_of(b5):
		assert_eq(hangar.scene_file_path, "res://ship_systems/hangars/ship_storage.tscn", hangar.name)


func test_a_cargo_shuttle_docks_in_the_main_hangar_and_launches_from_the_main_bay_with_its_cargo() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var shuttle := _ship()
	var id := shuttle.ship_id
	var pilot_id: int = shuttle.get_crew()[0].pilot_id
	assert_eq(shuttle.cargo.add(WATER, 40), 40)
	assert_eq(_dock_through_main_bay(shuttle), "", "docked")
	assert_true(shuttle.is_queued_for_deletion())
	assert_eq(_main().stored().size(), 1, "kept in the main hangar")
	assert_eq(_cobra().stored().size(), 28, "not in the cobra bays")
	await wait_physics_frames(2)

	var pilot := _aboard(pilot_id)
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids, id), "", "launched")
	var out := _launched()
	assert_not_null(out)
	if out == null:
		return
	assert_eq(out.ship_id, id, "the same shuttle")
	assert_eq(Content.registry.id_of(out.scene_file_path), SHUTTLE)
	assert_eq(out.cargo.units(WATER), 40, "its cargo intact")
	assert_eq(_main().stored().size(), 0)
	var launch := b5.get_node("rotation/Main Docking Bay/Launch") as Node3D
	assert_almost_eq(out.global_position.distance_to(launch.global_position), 0.0, 0.5,
			"out of the main bay, not off a cobra arm")
	assert_false(out.freeze, "no arm holds it")
	var outward := -launch.global_basis.z.normalized()
	var relative := out.linear_velocity - b5.motion_velocity()
	assert_gt(relative.dot(outward), 1.0, "moving out of the bay")
	var crewed := out.get_crew()
	assert_eq(crewed.size(), 1)
	assert_not_null(crewed[0].current_console if crewed.size() else null, "seated at its helm")


func test_the_main_bay_launch_points_out_of_the_bay() -> void:
	var launch := b5.get_node_or_null("rotation/Main Docking Bay/Launch") as Node3D
	assert_not_null(launch)
	if launch == null:
		return
	var approach := b5.get_node("rotation/Main Docking Bay/Approach") as Node3D
	var shape := _bay().get_child(0) as Node3D
	var out := (approach.global_position - shape.global_position).normalized()
	assert_gt(-launch.global_basis.z.normalized().dot(out), 0.99, "faces the approach")
	assert_gt((launch.global_position - shape.global_position).dot(out), 0.0, "in front of the bay")


func test_babylon_5s_own_starfury_docking_through_the_main_bay_goes_to_the_cobra_bays() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var pilot := b5.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids), "")
	var fury := _launched()
	fury.is_spawning = false
	fury.freeze = false
	assert_eq(_dock_through_main_bay(fury), "", "docked")
	assert_eq(_cobra().stored().size(), 28, "home in the cobra bays")
	assert_eq(_main().stored().size(), 0, "not the main hangar")


func test_a_starfury_homed_at_babylon_5_goes_to_the_cobra_bays() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	_cobra().take(_cobra().stored()[0])  # A space free in the cobra bays.
	var fury := _ship(STARFURY)
	fury.ownership = ShipOwnership.for_faction(ea.faction_id, b5.ship_id)
	assert_eq(_dock_through_main_bay(fury), "", "docked")
	assert_eq(_cobra().stored().size(), 28, "its home's cobra bays")


func test_a_starfury_of_babylon_5s_air_group_goes_to_the_cobra_bays() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	_cobra().take(_cobra().stored()[0])
	var fury := _ship(STARFURY)
	fury.get_crew()[0].wing_carrier_id = b5.ship_id
	assert_eq(_dock_through_main_bay(fury), "", "docked")
	assert_eq(_cobra().stored().size(), 28, "its pilot flies in B5's air group")


func test_a_visiting_starfury_goes_to_the_main_hangar_even_with_room_in_the_cobra_bays() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	_cobra().take(_cobra().stored()[0])
	var fury := _ship(STARFURY)  # Not based at B5, no home here, no wing of B5's.
	assert_eq(_dock_through_main_bay(fury), "", "docked")
	assert_eq(_cobra().stored().size(), 27, "the cobra bays are for B5's own")
	assert_eq(_main().stored().size(), 1, "a visitor: the main hangar")


func test_an_extra_starfury_of_babylon_5s_goes_to_the_main_hangar() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var fury := _ship(STARFURY)  # Cobra bays full: 28 kept.
	fury.ownership = ShipOwnership.for_faction(ea.faction_id, b5.ship_id)
	assert_eq(_dock_through_main_bay(fury), "", "docked")
	assert_eq(_main().stored().size(), 1, "no room in the cobra bays: the main hangar")


func test_a_neutral_ship_may_dock_and_a_hostile_one_may_not() -> void:
	var traders := galaxy.factions.create("Traders")
	var raiders := galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	var neutral := _ship(SHUTTLE, traders)
	var hostile := _ship(SHUTTLE, raiders)
	assert_eq(DockingPolicy.request_refusal(b5, neutral), "", "not hostile: may store its ship (Q6)")
	assert_string_contains(DockingPolicy.request_refusal(b5, hostile), "hostile", "hostile: turned away")
	assert_eq(_dock_through_main_bay(neutral), "", "docked")
	assert_eq(_main().stored().size(), 1)
	await wait_physics_frames(2)
	var pilot := b5.get_crew().filter(func(c: Character) -> bool: return c.faction == traders)[0] as Character
	assert_eq(b5.ready_room().refusal(pilot), "", "its pilot may wait in the ready room to launch")
	assert_ne((b5.get_node("Consoles/StationCommand") as Console).refusal(pilot), "", "but no further")
	var rows := ShipLaunch.choices_for(b5, pilot, galaxy.ids)
	assert_eq(rows.size(), 1, "only its own ship, none of B5's")


func test_a_cobra_bay_starfury_still_launches_off_an_arm() -> void:
	var pilot := b5.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids), "", "launched")
	var out := _launched()
	assert_not_null(out)
	if out == null:
		return
	assert_eq(Content.registry.id_of(out.scene_file_path), STARFURY)
	assert_true(out.freeze, "held on its arm")


func test_a_full_main_hangar_refuses_a_visitor() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	for i in 50:
		var record := ObjectRecord.new()
		record.kind = &"ship"
		record.content_id = SHUTTLE
		record.object_id = galaxy.ids.next_ship()
		_main().put(record)
	var visitor := _ship()
	assert_ne(DockingPolicy.request_refusal(b5, visitor), "", "full")
	assert_false(DockingPolicy.bring_aboard(b5, visitor), "not even without asking")
	assert_false(visitor.is_queued_for_deletion(), "it stays outside")


func test_the_main_bay_is_shared_with_docking() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var shuttle := _ship()
	var id := shuttle.ship_id
	var pilot_id: int = shuttle.get_crew()[0].pilot_id
	assert_eq(_dock_through_main_bay(shuttle), "")
	await wait_physics_frames(2)
	var inbound := _ship()
	assert_eq(b5.deck.request_dock(inbound), _bay(), "another ship is cleared for the bay")
	var pilot := _aboard(pilot_id)
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids, id), ShipLaunch.NO_FREE_BAY,
			"the shuttle waits while the bay is held")
	var fury_pilot := b5.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(b5, fury_pilot, galaxy.ids), "", "the cobra bays' arms aren't held")

	b5.deck.release(inbound)
	assert_eq(ShipLaunch.launch(b5, pilot, galaxy.ids, id), "", "the bay is free again")
	assert_false(b5.deck.may_launch_from(_bay()), "busy as the shuttle leaves")
	assert_null(b5.deck.request_dock(inbound), "a ship waits to dock behind the launch")


func test_the_picker_lists_ships_from_both_hangars() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var shuttle := _ship()
	var id := shuttle.ship_id
	var pilot_id: int = shuttle.get_crew()[0].pilot_id
	assert_eq(_dock_through_main_bay(shuttle), "")
	var rows := ShipLaunch.choices_for(b5, _aboard(pilot_id), galaxy.ids)
	assert_eq(rows.size(), 29, "28 Starfuries and the shuttle")
	var last: Dictionary = rows[rows.size() - 1]
	assert_eq(int(last.id), id)
	assert_eq(String(last.hangar), "Main Hangar", "where it launches from")
	assert_eq(String(rows[0].hangar), "Cobra Bay Hangar")


func test_a_launch_waiting_for_the_main_bay_doesnt_hold_up_the_cobra_bays() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var shuttle := _ship()
	var id := shuttle.ship_id
	var pilot_id: int = shuttle.get_crew()[0].pilot_id
	assert_eq(_dock_through_main_bay(shuttle), "")
	await wait_physics_frames(2)
	var inbound := _ship()
	assert_eq(b5.deck.request_dock(inbound), _bay(), "the bay is held for a ship coming in")
	var shuttle_pilot := _aboard(pilot_id)
	var fury_pilot := b5.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	assert_true(b5.deck.queue_launch(shuttle_pilot, id), "first in the queue, for the main bay")
	assert_true(b5.deck.queue_launch(fury_pilot), "behind it, for any arm")
	b5.deck.update(NetworkTime.tick)
	assert_eq(b5.deck.launches_waiting(), 1, "the Starfury went; the shuttle still waits")
	assert_true(shuttle_pilot in b5.get_crew(), "the shuttle's pilot is still aboard")
	assert_false(fury_pilot in b5.get_crew(), "the Starfury's pilot is out")


func test_a_ship_of_no_side_may_not_dock() -> void:
	var stray := _ship()
	stray.faction_id = FactionRegistry.NO_FACTION
	assert_ne(DockingPolicy.request_refusal(b5, stray), "",
			"its pilot couldn't sit in B5's ready room to leave again")


func test_a_visitors_starfury_stays_a_visitor_after_it_relaunches() -> void:
	if _main() == null:
		fail_test("no main hangar")
		return
	var traders := galaxy.factions.create("Traders")
	_cobra().take(_cobra().stored()[0])  # A space free in the cobra bays.
	var fury := _ship(STARFURY, traders)
	var id := fury.ship_id
	var pilot_id: int = fury.get_crew()[0].pilot_id
	assert_eq(_dock_through_main_bay(fury), "")
	assert_eq(_main().stored().size(), 1, "a visitor: the main hangar")
	await wait_physics_frames(2)
	assert_eq(ShipLaunch.launch(b5, _aboard(pilot_id), galaxy.ids, id), "", "launched from the main bay")
	var out := _launched()
	assert_eq(out.ship_id, id)
	assert_eq(out.ownership.home_id, 0, "B5 is no home of a visitor's ship")
	out.is_spawning = false
	await wait_physics_frames(2)
	b5.deck.update(NetworkTime.tick)  # The shuttle is clear: the main bay's rest starts.
	b5.deck.update(NetworkTime.tick + DeckControl.COOLDOWN_TICKS + 1)
	assert_eq(_dock_through_main_bay(out), "", "back again")
	assert_eq(_cobra().stored().size(), 27, "still not in the cobra bays")
	assert_eq(_main().stored().size(), 1, "the main hangar, its space kept for it")
