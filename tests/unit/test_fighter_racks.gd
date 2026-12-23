extends GutTest
## The Raider carrier's fighters on their racks (#58; owner, 2026-12-22): one
## model for each Raider fighter in its hangar, up to 21, for looks only.
## Clients are sent the number alone, in the carrier's component_state.

const CARRIER := &"b5:raider_carrier"
const FIGHTER := &"b5:raider_fighter"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var raiders: Faction
var system: System
var carrier: Ship
var racks: FighterRacks
var hangar: ShipStorage


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	raiders = galaxy.factions.create("Raiders")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	carrier = Content.instantiate(CARRIER)
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = raiders.faction_id
	racks = carrier.get_component(FighterRacks)
	hangar = carrier.get_component(ShipStorage)


func _stock(count: int, content_id := FIGHTER) -> void:
	for i in count:
		var record := ObjectRecord.new()
		record.kind = &"ship"
		record.content_id = content_id
		hangar.put(record)


func _pilot() -> Character:
	return carrier.spawn_crew(Character.pilot_data("Pilot", raiders.faction_id, 0, galaxy.ids.next_pilot()))


## The one ship out there besides the carrier.
func _launched() -> Ship:
	for ship: Ship in system.get_ships():
		if ship != carrier:
			return ship
	return null


## What the server sends clients of the racks, as they are sent it.
func _sent() -> Variant:
	return carrier.component_state.get(carrier.components().find(racks))


## The carrier as a client has it: a hangar it knows nothing of, and
## [param state] arriving with its spawn, before _ready.
func _on_a_client(state: Dictionary) -> FighterRacks:
	var copy: Ship = Content.instantiate(CARRIER)
	copy.component_state = state
	system.add_ship(copy)
	return copy.get_component(FighterRacks)


func test_an_empty_hangar_shows_none() -> void:
	assert_eq(_sent(), 0, "a number, never nothing: clients keep the last state they had")


func test_each_stored_fighter_is_on_a_rack() -> void:
	_stock(5)
	assert_eq(_sent(), 5)


func test_shuttles_are_not_shown() -> void:
	_stock(2, SHUTTLE)
	_stock(3)
	assert_eq(_sent(), 3)


func test_those_beyond_its_21_racks_stay_inside() -> void:
	_stock(24)
	assert_eq(racks.places().size(), 21)
	assert_eq(_sent(), 21, "and clients aren't told there are more")


func test_launching_empties_a_rack_and_docking_fills_it() -> void:
	_stock(4)
	await wait_physics_frames(2)
	assert_eq(ShipLaunch.launch(carrier, _pilot(), galaxy.ids), "")
	assert_eq(_sent(), 3, "launched")
	var fighter := _launched()
	assert_not_null(fighter)
	if fighter:
		assert_true(hangar.store(fighter))
		assert_eq(_sent(), 4, "docked")


func test_a_lost_fighters_rack_fills_when_its_replacement_is_in() -> void:
	_stock(4)
	await wait_physics_frames(2)
	assert_eq(ShipLaunch.launch(carrier, _pilot(), galaxy.ids), "")
	_launched().destroy()
	assert_eq(_sent(), 3, "lost")
	assert_eq(hangar.replacements().size(), 1)
	if hangar.replacements().size() == 1:
		hangar.arrive(hangar.replacements()[0])
		assert_eq(_sent(), 4, "replaced")


## An arena builds a new fighter at each launch, from a hangar that is empty:
## its racks are full, less the ships it has out.
func test_in_an_arena_only_the_ships_out_leave_a_rack_empty() -> void:
	galaxy.spawns.rules.unlimited_craft = true
	assert_eq(hangar.stored().size(), 0)
	assert_eq(_sent(), 21)
	await wait_physics_frames(2)
	assert_eq(ShipLaunch.launch(carrier, _pilot(), galaxy.ids), "")
	assert_eq(_sent(), 20, "one out")
	_launched().destroy()
	assert_eq(_sent(), 21, "lost, and a new one at once")


func test_a_client_that_comes_to_know_it_late_shows_as_many() -> void:
	_stock(7)
	var there := _on_a_client(carrier.component_state)
	assert_eq(there.shown, 7)


func test_a_client_follows_every_change() -> void:
	var there := _on_a_client(carrier.component_state)
	there.make_models()
	assert_eq(there.shown, 0)
	_stock(6)
	there.object.component_state = carrier.component_state
	assert_eq(there.shown, 6)
	assert_eq(there.models.multimesh.visible_instance_count, 6)
	hangar.take(hangar.stored()[0])
	there.object.component_state = carrier.component_state
	assert_eq(there.models.multimesh.visible_instance_count, 5)


func test_a_host_that_plays_sees_them_too() -> void:
	# The server is sent nothing: it looks at its own hangar.
	racks.make_models()
	_stock(6)
	await wait_process_frames(2)
	assert_eq(racks.models.multimesh.visible_instance_count, 6)


func test_a_client_keeps_what_it_was_sent() -> void:
	# Its own hangar is empty: counting that would clear the racks a frame later.
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	var client := SceneMultiplayer.new()
	client.multiplayer_peer = peer
	get_tree().set_multiplayer(client, racks.get_path())
	racks.make_models()
	racks.apply_state(6)
	await wait_process_frames(3)
	assert_eq(racks.shown, 6)
	get_tree().set_multiplayer(null, racks.get_path())
	peer.close()


func test_a_headless_machine_makes_no_models() -> void:
	assert_null(racks.models)
	assert_eq(racks.find_children("*", "GeometryInstance3D", true, false).size(), 0)


func test_the_models_are_for_looks_only() -> void:
	racks.make_models()
	assert_eq(racks.models.multimesh.instance_count, 21)
	assert_gt(racks.models.multimesh.mesh.get_surface_count(), 0, "the fighter's own mesh")
	assert_eq(racks.find_children("*", "CollisionObject3D", true, false).size(), 0)
	assert_eq(racks.find_children("*", "CollisionShape3D", true, false).size(), 0)


## Each lies belly down on its rack, between the arms (which the collision shape
## covers too: its outer face is their tips), nose the way the ship's is.
func test_every_place_is_on_a_rack_facing_the_nose() -> void:
	var faces: Array[Vector3] = []  # The middle of each rack's outer face: its node's origin.
	for shape in carrier.find_children("CollisionRack*", "CollisionShape3D", false, false):
		faces.append((shape as Node3D).position)
	assert_eq(faces.size(), 21)
	var taken := {}
	for place in racks.places():
		var at := carrier.global_transform.affine_inverse() * place.global_transform
		var out := Vector3(at.origin.x, at.origin.y, 0).normalized()
		assert_almost_eq(-at.basis.z, Vector3.FORWARD, Vector3.ONE * 0.001, "%s: nose forward" % place.name)
		assert_almost_eq(at.basis.y, out, Vector3.ONE * 0.001, "%s: belly to the hull" % place.name)
		for i in faces.size():
			var off := at.origin - faces[i]
			if off.length() < 5.0:
				taken[i] = true
				assert_between(off.dot(out), -4.0, -3.4, "%s: down on its rack" % place.name)
	assert_eq(taken.size(), 21, "one to a rack")
