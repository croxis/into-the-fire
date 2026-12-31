extends GutTest
## Nav beacons (owner, 2026-12-12; first piece of hyperspace slice 2): each
## system with a point in hyperspace (System.hyperspace_point) has a beacon there,
## a SpaceObject in the hyperspace zone named for its system ("Sol Beacon"). It
## has nothing to see or hit; it is found by its tachyon halo
## (SpaceObject.tachyon_halo_m, 30 km): any sensor inside picks it up, whatever
## the zone does to sensors (SensorMedium). Fog of war then shows it on the HUD
## and lets it be targeted, like a station.

const POINT := Vector3(0, 0, 50000)

var galaxy: Galaxy
var system: System
var hyperspace: System
var _was_player := 0


func before_each() -> void:
	_was_player = LocalGameManager.player_id
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	system.display_name = "Sol"
	system.hyperspace_point = POINT
	galaxy.zones.add_system(system)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)


func after_each() -> void:
	LocalGameManager.player_id = _was_player


func _beacons_in(zone: System) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for o in zone.get_objects():
		if o.tachyon_halo_m > 0.0 and not o.is_queued_for_deletion():
			out.append(o)
	return out


func _starfury(zone: System, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	return ship


func test_a_beacon_marks_each_point_in_hyperspace() -> void:
	NavBeacons.place_all(galaxy)
	var beacons := _beacons_in(hyperspace)
	assert_eq(beacons.size(), 1)
	if beacons.size() != 1:
		return
	var beacon := beacons[0]
	assert_eq(String(beacon.name), "Sol Beacon")
	assert_almost_eq(beacon.global_position, POINT, Vector3.ONE * 1e-6)
	assert_almost_eq(beacon.tachyon_halo_m, 30000.0, 1e-6, "owner: a 30 km tachyon halo")
	assert_ne(beacon.ship_id, 0, "a world ID: contacts and ghosts are keyed by it")
	assert_eq(beacon.faction_id, FactionRegistry.NO_FACTION)
	assert_false(beacon.takes_fire, "nothing to shoot")
	assert_eq(_beacons_in(system).size(), 0, "only in hyperspace")


func test_a_system_without_a_point_has_no_beacon() -> void:
	system.hyperspace_point = System.NO_HYPERSPACE_POINT
	NavBeacons.place_all(galaxy)
	assert_eq(_beacons_in(hyperspace).size(), 0)


func test_no_hyperspace_no_beacons() -> void:
	galaxy.zones.remove_child(hyperspace)
	hyperspace.free()
	NavBeacons.place_all(galaxy)
	assert_eq(_beacons_in(system).size(), 0)


func test_a_beacon_without_a_display_name_takes_the_systems() -> void:
	system.display_name = ""
	system.name = "ran"
	NavBeacons.place_all(galaxy)
	assert_eq(String(_beacons_in(hyperspace)[0].name), "Ran Beacon")


func test_a_ship_inside_the_halo_detects_the_beacon_through_hyperspace() -> void:
	NavBeacons.place_all(galaxy)
	var beacon := _beacons_in(hyperspace)[0]
	assert_not_null(hyperspace.sensor_medium, "hyperspace dulls sensors")
	var ship := _starfury(hyperspace, POINT + Vector3(29000, 0, 0))
	assert_true(ship.sensor_check(beacon), "29 km: inside the halo")
	assert_has(ship.detected_ships, beacon)


func test_a_ship_outside_the_halo_does_not() -> void:
	NavBeacons.place_all(galaxy)
	var beacon := _beacons_in(hyperspace)[0]
	var ship := _starfury(hyperspace, POINT + Vector3(31000, 0, 0))
	assert_false(ship.sensor_check(beacon), "31 km: outside it, and it gives off nothing else")
	ship.place(Transform3D(Basis(), POINT + Vector3(500, 0, 0)))
	assert_true(ship.sensor_check(beacon), "500 m, though nothing to see by eye")


func test_a_ship_without_sensors_finds_no_beacon() -> void:
	NavBeacons.place_all(galaxy)
	var beacon := _beacons_in(hyperspace)[0]
	var ship := _starfury(hyperspace, POINT + Vector3(100, 0, 0))
	ship.sensor = null
	assert_false(ship.sensor_check(beacon))


func test_the_halo_ignores_the_medium() -> void:
	var a := _starfury(hyperspace, Vector3.ZERO)
	var b: SpaceObject = Content.instantiate(&"b5:nav_beacon")
	add_child_autofree(b)
	b.global_position = Vector3(20000, 0, 0)
	var dark := SensorMedium.new()
	dark.em_range = 0.0
	dark.neutrino_range = 0.0
	dark.gravimetric_range = 0.0
	dark.visual_limit_m = 1.0
	assert_true(ShipSensors.detects(a.sensor, a.global_position, b, dark))


func test_an_object_without_a_halo_is_not_seen_on_top_of_a_sensor() -> void:
	var a := _starfury(hyperspace, Vector3.ZERO)
	var b: SpaceObject = Content.instantiate(&"b5:jump_point")
	add_child_autofree(b)
	b.global_position = Vector3.ZERO
	b.em_output = 0.0
	assert_false(ShipSensors.detects(a.sensor, a.global_position, b, hyperspace.sensor_medium),
			"no halo, nothing given off: not seen even at 0 m")


func test_the_beacon_is_a_contact_to_bracket_and_target() -> void:
	NavBeacons.place_all(galaxy)
	var beacon := _beacons_in(hyperspace)[0]
	var ship := _starfury(hyperspace, POINT + Vector3(1000, 0, 0))
	_host_flies(ship)
	hyperspace.ship_scanner_check()
	galaxy.fog.refresh()
	assert_has(ContactBrackets.contacts_in(hyperspace, ship), beacon)
	assert_eq(ContactBrackets.label_of(beacon), "Sol Beacon")
	assert_eq(ContactBrackets.side_of(beacon, null), ContactBrackets.Side.OTHER, "nobody's: amber")


## The host's own player flies [param ship].
func _host_flies(ship: Ship) -> void:
	var pilot := ship.spawn_crew(Character.pilot_data("Host", 0, 0, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 5
	_was_player = LocalGameManager.player_id
	LocalGameManager.player_id = 5


func test_a_beacon_the_host_flies_out_of_detection_of_leaves_their_hud() -> void:
	# Playtest, 2026-12-13: the host's machine has every object, so its HUD kept
	# marking a beacon (and holding it as target) that a joined client lost.
	NavBeacons.place_all(galaxy)
	var beacon := _beacons_in(hyperspace)[0]
	var ship := _starfury(hyperspace, POINT + Vector3(20000, 0, 0))
	_host_flies(ship)
	hyperspace.ship_scanner_check()
	galaxy.fog.refresh()
	galaxy.hud.targets.select(beacon)
	assert_eq(galaxy.hud.targets.target(), beacon, "in its halo")
	ship.place(Transform3D(Basis(), POINT + Vector3(40000, 0, 0)))
	hyperspace.ship_scanner_check()
	galaxy.fog.refresh()
	assert_does_not_have(ContactBrackets.contacts_in(hyperspace, ship), beacon)
	assert_null(galaxy.hud.targets.target(), "nor is it their target")


## Two friends and a beacon, the second friend beside the beacon and [param apart] from the first.
func _friend_by_beacon(apart: float) -> Array:
	NavBeacons.place_all(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	var friend := _starfury(hyperspace, POINT + Vector3(28000, 0, 0))
	var ship := _starfury(hyperspace, POINT + Vector3(28000 + apart, 0, 0))
	friend.faction_id = ea.faction_id
	ship.faction_id = ea.faction_id
	var pilot := ship.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 0, galaxy.ids.next_pilot()))
	hyperspace.ship_scanner_check()
	return [galaxy.fog.view_of(pilot)["picture"], friend, _beacons_in(hyperspace)[0], ship]


func test_friends_near_by_share_what_they_see_in_hyperspace() -> void:
	var seen := _friend_by_beacon(29000.0)
	assert_has(seen[0], seen[1], "the friend")
	assert_has(seen[0], seen[2], "and the beacon only they detect")


func test_friends_far_off_in_hyperspace_share_nothing() -> void:
	# Playtest, 2026-12-27: with every friend marked at any distance nobody got lost.
	var seen := _friend_by_beacon(31000.0)
	assert_does_not_have(seen[0], seen[1])
	assert_does_not_have(seen[0], seen[2])
	assert_has(seen[0], seen[3], "their own ship always")
	var pilot: Character = (seen[3] as Ship).get_crew()[0]
	assert_has(Engagement.seen_by_side(pilot, galaxy), seen[1], "NPCs' orders still know: raids need their scout")


func test_a_friend_in_another_zone_is_not_near() -> void:
	var seen := _friend_by_beacon(29000.0)
	var elsewhere := _starfury(system, (seen[3] as Ship).position)
	elsewhere.faction_id = (seen[3] as Ship).faction_id
	var pilot: Character = (seen[3] as Ship).get_crew()[0]
	assert_does_not_have(galaxy.fog.view_of(pilot)["picture"], elsewhere)


func test_an_excluded_friend_shares_nothing_near_by_either() -> void:
	var seen := _friend_by_beacon(29000.0)
	(seen[1] as Ship).excluded_from_picture = true
	var pilot: Character = (seen[3] as Ship).get_crew()[0]
	assert_does_not_have(galaxy.fog.view_of(pilot)["picture"], seen[2])


func test_in_normal_space_the_host_still_sees_everything_marked() -> void:
	var ship := _starfury(system, Vector3.ZERO)
	var other := _starfury(system, Vector3(0, 0, 900000))
	_host_flies(ship)
	system.ship_scanner_check()
	galaxy.fog.refresh()
	assert_has(ContactBrackets.contacts_in(system, ship), other)


func test_the_spawner_sends_beacons_to_clients() -> void:
	var spawner := hyperspace.get_node("ShipSpawner") as MultiplayerSpawner
	var path := ResourceUID.ensure_path(Content.path_of(&"b5:nav_beacon"))
	var listed := false
	for i in spawner.get_spawnable_scene_count():
		listed = listed or ResourceUID.ensure_path(spawner.get_spawnable_scene(i)) == path
	assert_true(listed, "a content object: listed by every system's spawner")


func test_testbox_has_a_beacon_for_each_system() -> void:
	var box: Galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(box)
	box.scenario_id = &"b5:testbox"
	assert_true(box.start_new_world())
	var names := []
	for b in _beacons_in(box.zones.hyperspace()):
		names.append(String(b.name))
	names.sort()
	assert_eq(names, ["Epsilon Eridani Beacon", "Proxima Beacon", "Sol Beacon"])


func test_nothing_leaves_a_ghost_in_hyperspace() -> void:
	# Owner, 2026-12-12: no ghost icons in hyperspace when beacons, gates or ships
	# leave detection; they just go.
	NavBeacons.place_all(galaxy)
	assert_false(hyperspace.leaves_ghosts)
	assert_false(FogOfWar.leaves_ghost(_beacons_in(hyperspace)[0]))
	var ship := _starfury(hyperspace, Vector3.ZERO)
	assert_false(FogOfWar.leaves_ghost(ship))
	var elsewhere := _starfury(system, Vector3.ZERO)
	assert_true(FogOfWar.leaves_ghost(elsewhere), "elsewhere a lost contact still leaves one")

