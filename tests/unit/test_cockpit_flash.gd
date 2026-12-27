extends GutTest
## The pilot's cockpit flash going into hyperspace (slice 1c, owner
## 2026-12-05): white at the moment their own ship reaches the transition, held
## while the server catches up and the ship arrives in hyperspace on this
## client (it runs ahead of the server), then fading as in the reference clip
## (about 0.5 s). Held 2 s at most, so a lost ship never leaves the screen white.

var flash: CockpitFlash
var galaxy: Galaxy
var system: System
var point: SpaceObject


func before_each() -> void:
	flash = CockpitFlash.new()
	add_child_autofree(flash)
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	point = Content.instantiate(&"b5:jump_point")
	system.add_object(point)


func _riding(start_tick: int) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	var hazard: VortexHazard = point.get_component(VortexHazard)
	ship.rides.start_entry(EntryRide.into(hazard, Transform3D(Basis(), Vector3(0, 0, -5)), Vector3(0, 0, -400),
			10.0, start_tick, 120, 30).to_data())
	return ship


func _other_ship() -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	return ship


func test_no_flash_flying_normally() -> void:
	assert_eq(flash.update(100.0, _other_ship(), 0.0), 0.0)


func test_white_at_the_transition() -> void:
	var ship := _riding(1000)
	assert_eq(flash.update(1050.0, ship, 0.0), 0.0, "riding in, not there yet")
	assert_gt(flash.update(1117.0, ship, 0.1), 0.0, "rising just before")
	assert_eq(flash.update(1120.0, ship, 0.2), 1.0, "white as it reaches the transition")


func test_held_until_the_new_ship_arrives_then_fades() -> void:
	var ship := _riding(1000)
	flash.update(1120.0, ship, 1.0)
	assert_eq(flash.update(1125.0, ship, 1.1), 1.0, "still the old ship: the server hasn't moved it yet")
	assert_eq(flash.update(1130.0, null, 1.2), 1.0, "no ship: on its way")
	var arrived := _other_ship()
	assert_eq(flash.update(1140.0, arrived, 1.3), 1.0, "the new ship: fading from now")
	assert_almost_eq(flash.update(1155.0, arrived, 1.55), 0.5, 0.01)
	assert_eq(flash.update(1170.0, arrived, 1.8), 0.0, "gone after 0.5 s")


func test_held_two_seconds_at_most() -> void:
	var ship := _riding(1000)
	flash.update(1120.0, ship, 1.0)
	assert_eq(flash.update(1200.0, null, 2.9), 1.0)
	assert_almost_eq(flash.update(1230.0, null, 3.25), 0.5, 0.01, "fading after 2 s of white")
	assert_eq(flash.update(1260.0, null, 3.6), 0.0)


func _riding_out() -> Ship:
	var ship := _other_ship()
	ship.ride_data = VortexRide.out_of(Transform3D(), Vector2.ZERO, 9500.0, 300.0, 1121, 90, 13330.0).to_data()
	return ship


func test_no_white_for_a_ship_that_died_rising() -> void:
	# Destroyed in the last moments of its ride (a collapse): the player's
	# next ship is a respawn, not one riding out of hyperspace. No flash.
	var ship := _riding(1000)
	assert_gt(flash.update(1117.0, ship, 0.0), 0.0, "rising")
	assert_lt(flash.update(1118.0, null, 0.02), 1.0, "gone: not white yet, it may have died")
	assert_eq(flash.update(1150.0, _other_ship(), 0.5), 0.0, "a respawn: no flash")


func test_white_when_it_comes_out_of_hyperspace_before_the_end() -> void:
	# The host: the server moves the ship the moment it reaches the
	# transition, so its ride may end before the flash was full.
	var ship := _riding(1000)
	flash.update(1117.0, ship, 0.0)
	flash.update(1118.0, null, 0.02)
	assert_eq(flash.update(1119.0, _riding_out(), 0.04), 1.0, "white as it arrives, then fading")
	assert_almost_eq(flash.update(1134.0, null, 0.29), 0.5, 0.01)


func test_a_ship_lost_while_rising_stops_the_flash_in_time() -> void:
	var ship := _riding(1000)
	flash.update(1117.0, ship, 0.0)
	flash.update(1118.0, null, 0.02)
	assert_almost_eq(flash.update(1150.0, null, 0.6), 0.67, 0.01, "waiting: held where it was")
	assert_eq(flash.update(1200.0, null, 1.1), 0.0, "nothing came within a second: no flash")


func test_a_new_ship_a_round_trip_later_still_flashes() -> void:
	# A remote client: the old ship's despawn and the new one's spawn arrive apart.
	var ship := _riding(1000)
	flash.update(1117.0, ship, 0.0)
	flash.update(1118.0, null, 0.02)
	assert_eq(flash.update(1160.0, _riding_out(), 0.7), 1.0, "white as it arrives, then fading")


func test_the_pilot_and_the_host_time_it_by_their_own_tick() -> void:
	# A passenger's client (not predicting the ship) times it by where it draws
	# the ship instead (Galaxy.shown_tick); tests run as the server.
	var ship := _riding(1000)
	assert_true(CockpitFlash.on_own_clock(ship), "the server")
	ship.prediction_forced = true
	assert_true(CockpitFlash.on_own_clock(ship), "the pilot")
