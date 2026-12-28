extends GutTest
## Hangars, slice 1 (#44; owner 2026-12-21): a small ship that docks is kept in
## one of its carrier's hangars (ShipStorage) as a record, and launching brings
## the same ship back out: its ID, hull and systems' damage. A full hangar
## turns visitors away but keeps a space for every ship based there while it is
## out. A carrier with no hangar still frees docked ships and launches new ones.

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)

## A Hyperion with no hangar, whatever its scene has: these tests give it their
## own, or test a carrier without one.
func _hyperion() -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	for node in carrier.find_children("*", "", true, false):
		if node is ShipStorage:
			node.get_parent().remove_child(node)
			node.free()
	return carrier


## A Hyperion with one hangar of [param capacity] spaces for Starfuries, empty.
func _carrier(capacity := 4) -> Ship:
	var carrier: Ship = _hyperion()
	carrier.ship_id = galaxy.ids.next_ship()
	var hangar := ShipStorage.new()
	hangar.name = &"Hangar"
	hangar.capacity = capacity
	hangar.accepts = [&"b5:aurora_starfury"]
	carrier.add_child(hangar)
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	return carrier


func _hangar(carrier: Ship) -> ShipStorage:
	return carrier.get_component(ShipStorage) as ShipStorage


func _fighter(content_id := &"b5:aurora_starfury") -> Ship:
	var fighter: Ship = Content.instantiate(content_id)
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = aircrew.faction_id
	fighter.spawn_crew(Character.pilot_data("Alpha %d" % fighter.ship_id, aircrew.faction_id, 0,
			galaxy.ids.next_pilot()))
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 3000)))
	return fighter


func _aboard(carrier: Ship, pilot_id: int) -> Character:
	for c in carrier.get_crew():
		if c.pilot_id == pilot_id and not c.is_queued_for_deletion():
			return c
	return null


## [param carrier]'s launch of [param pilot]: the ship they fly out in, or null.
func _launch(carrier: Ship, pilot: Character) -> Ship:
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "", "launched")
	for ship in system.get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			return ship
	return null


func test_a_docked_ship_leaves_its_factions_list() -> void:
	var carrier := _carrier()
	var fighter := _fighter()
	assert_has(ea.owned_ships, fighter, "kept on the top faction")
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	assert_does_not_have(ea.owned_ships, fighter, "its node is freed: only its record is kept")


func test_a_damaged_starfury_docks_and_comes_back_out_the_same_ship() -> void:
	var carrier := _carrier()
	var fighter := _fighter()
	var id := fighter.ship_id
	var pilot_id: int = fighter.get_crew()[0].pilot_id
	fighter.health = 37
	fighter.system_healths[0].damage(5.0)
	var points := fighter.system_points
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	assert_true(fighter.is_queued_for_deletion(), "its node goes, as before")
	assert_eq(_hangar(carrier).stored().size(), 1, "its record stays, in the hangar")
	var pilot := _aboard(carrier, pilot_id)
	assert_not_null(pilot, "its crew come aboard as before")
	await wait_physics_frames(1)

	var out := _launch(carrier, pilot)
	assert_not_null(out)
	if out == null:
		return
	assert_eq(out.ship_id, id, "the same ship")
	assert_eq(out.health, 37, "its hull damage")
	assert_eq(out.system_points, points, "its systems' damage")
	assert_eq(out.faction_id, aircrew.faction_id)
	assert_eq(_hangar(carrier).stored().size(), 0, "out of the hangar")


func test_a_full_hangar_turns_a_visitor_away_but_takes_back_its_own() -> void:
	var carrier := _carrier(1)
	var own := _fighter()
	var pilot_id: int = own.get_crew()[0].pilot_id
	assert_true(DockingPolicy.bring_aboard(carrier, own))
	await wait_physics_frames(1)
	own = _launch(carrier, _aboard(carrier, pilot_id))
	assert_eq(_hangar(carrier).stored().size(), 0, "empty")

	var visitor := _fighter()
	assert_ne(DockingPolicy.request_refusal(carrier, visitor), "", "full: its own is out, its space kept")
	assert_ne(DockingPolicy.refusal(carrier, visitor), "")
	assert_false(DockingPolicy.bring_aboard(carrier, visitor), "not even without asking")
	assert_false(visitor.is_queued_for_deletion(), "the visitor stays outside")

	own.is_spawning = false
	assert_eq(DockingPolicy.request_refusal(carrier, own), "", "its own ship may come home")
	assert_true(DockingPolicy.bring_aboard(carrier, own))
	assert_eq(_hangar(carrier).stored().size(), 1)


func test_a_lost_ship_keeps_its_space_for_its_replacement() -> void:
	# Its home is the carrier (based where it first flew from): replaced (#48).
	var carrier := _carrier(1)
	var own := _fighter()
	var pilot_id: int = own.get_crew()[0].pilot_id
	DockingPolicy.bring_aboard(carrier, own)
	await wait_physics_frames(1)
	own = _launch(carrier, _aboard(carrier, pilot_id))
	own.destroy()
	assert_eq(_hangar(carrier).replacements().size(), 1)
	assert_ne(DockingPolicy.request_refusal(carrier, _fighter()), "", "kept for the replacement")


func test_a_ship_that_changes_zone_keeps_its_space_and_is_replaced() -> void:
	var carrier := _carrier(1)
	var own := _fighter()
	var pilot_id: int = own.get_crew()[0].pilot_id
	DockingPolicy.bring_aboard(carrier, own)
	await wait_physics_frames(1)
	own = _launch(carrier, _aboard(carrier, pilot_id))
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "Elsewhere"
	galaxy.zones.add_system(elsewhere)
	var moved := ZoneTransfer.move(own, elsewhere, Transform3D(), Vector3.ZERO, Vector3.ZERO)
	await wait_physics_frames(1)
	assert_ne(DockingPolicy.request_refusal(carrier, _fighter()), "", "its space is still kept")
	moved.destroy()
	# It keeps its home through the jump (#35), so losing it there is losing a
	# ship based here: its replacement takes the space (#48), as at home.
	assert_eq(_hangar(carrier).replacements().size(), 1, "lost there: a replacement on its way")
	assert_ne(DockingPolicy.request_refusal(carrier, _fighter()), "", "the space waits for it")


func test_a_ship_kept_in_another_hangar_frees_its_space_at_home() -> void:
	var home := _carrier(1)
	var away := _carrier(1)
	var own := _fighter()
	var pilot_id: int = own.get_crew()[0].pilot_id
	DockingPolicy.bring_aboard(home, own)
	await wait_physics_frames(1)
	own = _launch(home, _aboard(home, pilot_id))
	own.is_spawning = false
	assert_true(DockingPolicy.bring_aboard(away, own))
	assert_eq(DockingPolicy.request_refusal(home, _fighter()), "", "its space at home is free")


func test_a_hangar_never_takes_a_capital_ship() -> void:
	var carrier := _carrier()
	_hangar(carrier).accepts = []  # Any small ship.
	var capital: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(capital)
	assert_false(_hangar(carrier).takes(capital))


func test_a_hangar_takes_only_its_types_and_others_dock_as_before() -> void:
	# A type no hangar takes is freed on docking, as every docked ship was
	# before hangars.
	var carrier := _carrier()
	_hangar(carrier).accepts = [&"b5:raider_fighter"]
	var other := _fighter()  # It fits the bay, but not this hangar.
	assert_false(_hangar(carrier).takes(other))
	assert_true(DockingPolicy.bring_aboard(carrier, other))
	assert_true(other.is_queued_for_deletion())
	assert_eq(_hangar(carrier).stored().size(), 0, "not kept")


func test_a_carrier_without_a_hangar_launches_new_ships() -> void:
	var carrier: Ship = _hyperion()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	var fighter := _fighter()
	var id := fighter.ship_id
	var pilot_id: int = fighter.get_crew()[0].pilot_id
	assert_true(DockingPolicy.bring_aboard(carrier, fighter))
	await wait_physics_frames(1)
	var out := _launch(carrier, _aboard(carrier, pilot_id))
	assert_ne(out.ship_id, id, "a new ship, as before hangars")


func test_babylon_5s_cobra_bays_hold_28_starfuries() -> void:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	system.add_station(b5)
	var hangars := b5.get_components(ShipStorage)
	assert_eq(hangars.size(), 2, "the cobra bays, then the main hangar (#47)")
	var cobra := hangars[0] as ShipStorage
	assert_eq(cobra.capacity, 28)
	assert_eq(cobra.accepts, [&"b5:aurora_starfury"] as Array[StringName], "Starfuries only")
	assert_eq(cobra.stored().size(), 28, "full at the start")
	assert_eq(cobra.stored()[0].content_id, &"b5:aurora_starfury")


func test_babylon_5_launches_a_stored_starfury() -> void:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	var cobra := b5.get_component(ShipStorage) as ShipStorage
	var pilot := b5.spawn_crew(Character.pilot_data("Alpha", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	var out := _launch(b5, pilot)
	assert_not_null(out)
	if out == null:
		return
	assert_eq(Content.registry.id_of(out.scene_file_path), &"b5:aurora_starfury")
	assert_gt(out.ship_id, 0, "a stocked Starfury gets its ID as it first flies")
	assert_eq(cobra.stored().size(), 27)
	# A visitor: the cobra bays have no room (one space kept for the one out),
	# so it goes to the main hangar, which takes any small ship (#47).
	var visitor := _fighter()
	assert_eq(ShipStorage.for_ship(b5, visitor), b5.get_node("MainHangar"), "a visitor: the main hangar")


func test_get_components_finds_every_hangar() -> void:
	var carrier: Ship = _hyperion()
	for i in 2:
		carrier.add_child(ShipStorage.new())
	system.add_ship(carrier)
	assert_eq(carrier.get_components(ShipStorage).size(), 2)
	assert_eq(carrier.get_components(Market).size(), 0)
