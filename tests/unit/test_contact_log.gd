extends GutTest
## ContactLog: a client's record of ships its side has lost contact with, and
## where to draw their ghosts (netcode slice N5c, fog of war).

const DT := 1.0 / 60.0

var contacts: ContactLog


func before_each() -> void:
	contacts = ContactLog.new(DT)


func _lost(ship_id: int, at: Vector3, velocity := Vector3.ZERO, tick := 600, immobile := false) -> void:
	contacts.lost(ship_id, {
		"name": "Narn Cruiser", "faction_id": 7, "system": "ran",
		"transform": Transform3D(Basis(), at), "velocity": velocity,
		"immobile": immobile, "tick": tick,
	})


func test_a_ghost_starts_where_the_ship_was_last_seen() -> void:
	_lost(3, Vector3(100, 0, 0), Vector3(60, 0, 0))
	assert_eq(contacts.ghosts(600.0), [3] as Array[int])
	assert_almost_eq(contacts.ghost_position(3, 600.0), Vector3(100, 0, 0), Vector3.ONE * 1e-9)
	assert_almost_eq(contacts.ghost_alpha(3, 600.0), 1.0, 1e-9)


func test_a_ghost_drifts_on_the_last_known_course() -> void:
	# Dead reckoning: 60 m/s for 2 s.
	_lost(3, Vector3(100, 0, 0), Vector3(60, 0, 0))
	assert_almost_eq(contacts.ghost_position(3, 720.0), Vector3(220, 0, 0), Vector3.ONE * 1e-9)


func test_a_ghost_fades_out_over_the_fade_time() -> void:
	_lost(3, Vector3.ZERO)
	var half := 600.0 + contacts.fade_seconds / 2.0 / DT
	assert_almost_eq(contacts.ghost_alpha(3, half), 0.5, 1e-6)
	var gone := 600.0 + contacts.fade_seconds / DT
	assert_eq(contacts.ghost_alpha(3, gone), 0.0)
	assert_eq(contacts.ghosts(gone), [] as Array[int])


func test_the_fade_time_can_be_changed() -> void:
	# A client (and later fleet management) setting; 30 s by default.
	assert_eq(contacts.fade_seconds, 30.0)
	contacts.fade_seconds = 10.0
	_lost(3, Vector3.ZERO)
	assert_eq(contacts.ghosts(600.0 + 11.0 / DT), [] as Array[int])


func test_a_stations_ghost_stays_put_for_good() -> void:
	# Stations and other immobile objects: permanent, and they don't drift.
	_lost(1, Vector3(5, 0, 0), Vector3(60, 0, 0), 600, true)
	var much_later := 600.0 + 3600.0 / DT
	assert_eq(contacts.ghosts(much_later), [1] as Array[int])
	assert_eq(contacts.ghost_alpha(1, much_later), 1.0)
	assert_almost_eq(contacts.ghost_position(1, much_later), Vector3(5, 0, 0), Vector3.ONE * 1e-9)


func test_a_faded_contact_is_still_on_record_with_when_it_was_last_seen() -> void:
	# For future UI: when and where each object was last seen.
	_lost(3, Vector3(100, 0, 0), Vector3.ZERO, 600)
	var gone := 600.0 + contacts.fade_seconds / DT + 1
	assert_eq(contacts.ghosts(gone), [] as Array[int])
	var c: Dictionary = contacts.get_contact(3)
	assert_eq(c["last_seen_tick"], 600)
	assert_eq(c["name"], "Narn Cruiser")
	assert_false(c["in_contact"])


func test_contact_regained_ends_the_ghost() -> void:
	_lost(3, Vector3.ZERO)
	contacts.regained(3)
	assert_eq(contacts.ghosts(601.0), [] as Array[int])
	assert_true(contacts.get_contact(3)["in_contact"])
	_lost(3, Vector3(9, 0, 0), Vector3.ZERO, 900)  # Lost again: a new ghost from there.
	assert_almost_eq(contacts.ghost_position(3, 900.0), Vector3(9, 0, 0), Vector3.ONE * 1e-9)


func test_unknown_contacts_have_no_ghost() -> void:
	assert_eq(contacts.ghosts(0.0), [] as Array[int])
	assert_true(contacts.get_contact(42).is_empty())
	contacts.regained(42)  # Nothing to do, no error.


## Ghosts near a body on rails (star systems): Ran's Babylon 5 orbits Epsilon III
## at 2,257 m/s. A ghost left in the zone's frame fell behind it at that speed;
## it goes with the body the server says the contact moved with ("body").

func _ran() -> Ephemeris:
	return Ephemeris.new(load(Content.path_of(&"b5:epsilon_eridani")) as CelestialSystem)


func _at(ephemeris: Ephemeris, body: StringName, tick: float) -> Vector3:
	return ephemeris.position_of(body, System.seconds_at(tick))


func _lost_near(ephemeris: Ephemeris, body: StringName, offset: Vector3, relative: Vector3,
		immobile := false) -> void:
	var t := System.seconds_at(600)
	contacts.lost(3, {
		"name": "Raider", "faction_id": 7, "system": "ran",
		"transform": Transform3D(Basis(), ephemeris.position_of(body, t) + offset),
		"velocity": ephemeris.velocity_of(body, t) + relative,
		"immobile": immobile, "tick": 600, "body": body,
	})


func test_a_ghost_beside_babylon_5_stays_beside_it() -> void:
	var ephemeris := _ran()
	_lost_near(ephemeris, &"babylon_5", Vector3(500, 0, 0), Vector3.ZERO)
	var later := 600.0 + 10.0 / DT  # 10 s: B5 has gone 22.6 km on.
	assert_almost_eq(contacts.ghost_position(3, later, ephemeris) - _at(ephemeris, &"babylon_5", later),
			Vector3(500, 0, 0), Vector3.ONE * 1e-3)


func test_a_ghost_beside_babylon_5_drifts_at_its_speed_relative_to_it() -> void:
	var ephemeris := _ran()
	_lost_near(ephemeris, &"babylon_5", Vector3(500, 0, 0), Vector3(0, 0, -60))
	var later := 600.0 + 2.0 / DT
	assert_almost_eq(contacts.ghost_position(3, later, ephemeris) - _at(ephemeris, &"babylon_5", later),
			Vector3(500, 0, -120), Vector3.ONE * 1e-3)


func test_a_ghost_of_a_station_on_rails_stays_on_them_for_good() -> void:
	var ephemeris := _ran()
	_lost_near(ephemeris, &"babylon_5", Vector3.ZERO, Vector3.ZERO, true)
	var much_later := 600.0 + 3600.0 / DT
	assert_eq(contacts.ghost_alpha(3, much_later), 1.0)
	assert_almost_eq(contacts.ghost_position(3, much_later, ephemeris),
			_at(ephemeris, &"babylon_5", much_later), Vector3.ONE * 1e-3)


func test_a_ghost_far_from_babylon_5_drifts_as_before() -> void:
	# Epsilon III is held still: relative to it is the zone's frame.
	var ephemeris := _ran()
	_lost_near(ephemeris, &"epsilon_iii", Vector3(0, 0, 1000e3), Vector3(60, 0, 0))
	var seen: Vector3 = (contacts.get_contact(3)["transform"] as Transform3D).origin
	assert_almost_eq(contacts.ghost_position(3, 720.0, ephemeris), seen + Vector3(120, 0, 0),
			Vector3.ONE * 1e-3)


func test_without_a_body_or_ephemeris_a_ghost_stays_in_the_zones_frame() -> void:
	_lost(3, Vector3(100, 0, 0), Vector3(60, 0, 0))
	assert_almost_eq(contacts.ghost_position(3, 720.0, _ran()), Vector3(220, 0, 0), Vector3.ONE * 1e-9)
	var ephemeris := _ran()
	_lost_near(ephemeris, &"babylon_5", Vector3(500, 0, 0), Vector3.ZERO)
	var seen: Vector3 = (contacts.get_contact(3)["transform"] as Transform3D).origin
	var v: Vector3 = contacts.get_contact(3)["velocity"]
	assert_almost_eq(contacts.ghost_position(3, 720.0), seen + v * 2.0, Vector3.ONE * 1e-6,
			"no ephemeris here: dead reckoning in the zone's frame")
