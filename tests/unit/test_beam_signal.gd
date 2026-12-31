extends GutTest
## How well a ship receives the beam it flies along (hyperspace slice 2 step 3,
## owner 2026-12-13): the server works it out (BeamSense) and tells only the
## pilot, and their HUD shows it (BeamCue): a circle straight ahead, and an
## arrow toward the beam's middle while the signal is below 90%.

const Build := preload("res://tests/unit/build.gd")
const RAN := Vector3.ZERO
const SOL := Vector3(-100000, 0, 0)
const MIDDLE := Vector3(-50000, 0, 0)

var galaxy: Galaxy
var normal: System
var hyperspace: System


func before_each() -> void:
	galaxy = Build.galaxy(self)
	normal = Build.system(galaxy, "Ran", RAN)
	Build.system(galaxy, "Sol", SOL)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)


# --- The signal ----------------------------------------------------------------

func test_the_signal_falls_off_from_the_middle_of_the_beam() -> void:
	assert_eq(TachyonBeams.strength_at(0.0, 1.0), 1.0)
	assert_almost_eq(TachyonBeams.strength_at(300.0, 1.0), 0.9, 1e-6)
	assert_almost_eq(TachyonBeams.strength_at(900.0, 1.0), 0.5, 1e-6)
	assert_gt(TachyonBeams.strength_at(2999.0, 1.0), 0.0)
	assert_eq(TachyonBeams.strength_at(3001.0, 1.0), 0.0, "cut off past 3 km")


func test_a_ship_senses_the_beam_and_which_way_its_middle_is() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE + Vector3(0, 900, 0))
	ship.beam.sense()
	assert_almost_eq(ship.beam.strength, 0.5, 1e-6)
	assert_almost_eq(ship.beam.toward, Vector3.DOWN, Vector3.ONE * 1e-6)


func test_off_the_beam_there_is_nothing() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE + Vector3(0, 900, 0))
	ship.beam.sense()
	ship.place(Transform3D(Basis(), MIDDLE + Vector3(0, 3500, 0)))
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)
	assert_eq(ship.beam.toward, Vector3.ZERO, "no direction given away either")



# --- Wide near the beacons (owner, 2026-12-28) ------------------------------------

func _sense_at(at: Vector3, facing := Vector3.FORWARD) -> BeamSense:
	var ship := Build.starfury(galaxy, hyperspace, null, at)
	ship.place(Transform3D(Basis.looking_at(facing, Vector3.BACK if absf(facing.y) > 0.9 else Vector3.UP), at))
	ship.beam.sense()
	return ship.beam


func test_in_a_halo_the_beam_is_received_far_off_it() -> void:
	# Playtest: burning for Ran with the exit's speed still across the beam, 100 s took the ship
	# out of the halo, off the beam, and past 3 km the arrow that shows it was gone.
	var beam := _sense_at(SOL + Vector3(15000, 20000, 0))
	assert_gt(beam.strength, 0.0)
	assert_lt(beam.strength, 0.01, "as weak as the distance makes it")
	assert_almost_eq(beam.toward, Vector3.DOWN, Vector3.ONE * 1e-6)
	assert_eq(BeamCue.percent(beam.strength), 1, "not 0, which is a lost beam")
	assert_eq(BeamCue.percent(0.0), 0)


func test_past_the_halo_it_narrows() -> void:
	# 40 km from the beacon, half way from 30 to 50: received 16.5 km out.
	assert_gt(_sense_at(SOL + Vector3(sqrt(40000.0 ** 2 - 16000.0 ** 2), 16000, 0)).strength, 0.0)
	assert_eq(_sense_at(SOL + Vector3(sqrt(40000.0 ** 2 - 17000.0 ** 2), 17000, 0)).strength, 0.0)
	assert_eq(_sense_at(MIDDLE + Vector3(0, 3300, 0)).strength, 0.0, "3 km at 50: Raider carriers wait there")


func test_a_ship_just_out_of_a_halo_off_the_beam_is_not_lost() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, SOL + Vector3(32000, 12000, 0))
	assert_false(hyperspace.get_objects().any(func(o: SpaceObject) -> bool:
			return o.in_tachyon_halo(ship.global_position)))
	hyperspace.ship_scanner_check()
	assert_false(ship.lost.is_lost())


func test_in_a_halo_the_arrow_is_for_the_beam_the_ship_faces() -> void:
	var down := SpaceObject.new()
	add_child_autofree(down)
	down.global_position = SOL + Vector3(0, -100000, 0)
	var sol: SpaceObject = hyperspace.get_objects().filter(func(o: SpaceObject) -> bool:
			return o.name == "Sol Beacon")[0]
	hyperspace.beams.link(sol, down)
	var at := SOL + Vector3(8000, -6000, 0)  # Nearer the beam to Ran.
	assert_almost_eq(_sense_at(at, Vector3.RIGHT).toward, Vector3.UP, Vector3.ONE * 1e-6, "for Ran")
	assert_almost_eq(_sense_at(at, Vector3.DOWN).toward, Vector3.LEFT, Vector3.ONE * 1e-6, "for the other")
	assert_almost_eq(_sense_at(SOL + Vector3(8000, -2000, 0), Vector3.DOWN).toward, Vector3.UP,
			Vector3.ONE * 1e-6, "but the beam it is on comes first")


func test_no_tachyon_sensor_no_signal() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE)
	ship.sensor = ship.sensor.duplicate()
	ship.sensor.tachyon_sensitive = 0.0
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)


func test_normal_space_has_no_beams() -> void:
	var ship := Build.starfury(galaxy, normal, null, MIDDLE)
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)


func test_flying_senses_it() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE)
	for tick in BeamSense.INTERVAL_TICKS:
		ship._rollback_tick(1.0 / 60.0, tick, true)
	assert_gt(ship.beam.strength, 0.9)


func test_with_any_signal_the_beacons_at_both_ends_are_detected() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE + Vector3(0, 2900, 0))
	for title: String in ["Ran", "Sol"]:
		var beacon := hyperspace.get_node("ships/%s Beacon" % title) as SpaceObject
		assert_true(ship.sensor_check(beacon), title)
		ship.place(Transform3D(Basis(), MIDDLE + Vector3(0, 3100, 0)))
		assert_false(ship.sensor_check(beacon), title)
		ship.place(Transform3D(Basis(), MIDDLE + Vector3(0, 2900, 0)))


# --- The HUD -------------------------------------------------------------------

func test_the_circle_goes_from_grey_through_white_to_green() -> void:
	assert_eq(BeamCue.color_for(0.0), BeamCue.NO_SIGNAL)
	assert_eq(BeamCue.color_for(0.1), BeamCue.WEAK)
	assert_eq(BeamCue.color_for(0.5), BeamCue.WEAK)
	assert_true(BeamCue.color_for(0.7).is_equal_approx(BeamCue.WEAK.lerp(BeamCue.STRONG, 0.5)))
	assert_eq(BeamCue.color_for(0.9), BeamCue.STRONG)
	assert_eq(BeamCue.color_for(1.0), BeamCue.STRONG)


func test_the_arrow_shows_only_with_a_signal_below_90_percent() -> void:
	assert_false(BeamCue.shows_arrow(0.0))
	assert_true(BeamCue.shows_arrow(0.08))
	assert_true(BeamCue.shows_arrow(0.89))
	assert_false(BeamCue.shows_arrow(0.9))


func test_only_the_pilot_in_hyperspace_gets_it() -> void:
	for zone: System in [normal, hyperspace]:
		var ship := Build.starfury(galaxy, zone, null, MIDDLE)
		var pilot := Build.npc(galaxy, ship, "Pilot")
		assert_null(BeamCue.ship_for(pilot), "not at the helm")
		(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
		assert_eq(BeamCue.ship_for(pilot), ship if zone == hyperspace else null, zone.name)
	assert_null(BeamCue.ship_for(null))


func test_the_arrow_turns_with_the_view() -> void:
	# The same direction is down for a level view, and up for one rolled over.
	var surface := HudSurface.new()
	surface._camera = Camera3D.new()
	add_child_autofree(surface._camera)
	assert_almost_eq(surface.across(Vector3.DOWN), Vector2.DOWN, Vector2.ONE * 1e-6)
	surface._camera.rotate_z(PI)
	assert_almost_eq(surface.across(Vector3.DOWN), Vector2.UP, Vector2.ONE * 1e-6)


func test_on_the_cockpit_glass_it_turns_with_the_pilots_eye() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, MIDDLE)
	ship.place(Transform3D(Basis(Vector3.UP, 1.0), MIDDLE))
	var glass := GlassSurface.new(ship.get_node("AuoraStarfuryWindow"), Vector2(512, 512))
	glass.look_from(Transform3D(Basis(Vector3.FORWARD, PI / 2.0), MIDDLE))  # Rolled right.
	assert_almost_eq(glass.across(Vector3.DOWN), Vector2.RIGHT, Vector2.ONE * 1e-5)


func test_every_targeting_hud_has_it() -> void:
	var hud: Control = load("res://ui/hud/targeting_hud.tscn").instantiate()
	add_child_autofree(hud)
	assert_not_null(hud.get_node_or_null("BeamCue") as BeamCue)


# --- Rings where the beams leave a halo (owner, 2026-12-28) -----------------------

func _beacon(title: String) -> SpaceObject:
	return hyperspace.get_node("ships/%s Beacon" % title) as SpaceObject


func test_in_a_halo_the_pilot_is_told_which_beacons_its_beams_go_to() -> void:
	var beam := _sense_at(SOL + Vector3(5000, 9000, 0))
	assert_eq(beam.relays, PackedInt64Array([_beacon("Sol").ship_id, _beacon("Ran").ship_id]))
	assert_true(_sense_at(MIDDLE).relays.is_empty(), "on the beam, but in no halo")


func test_without_sensors_no_rings() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, SOL)
	ship.sensor = null
	ship.beam.sense()
	assert_true(ship.beam.relays.is_empty())


func test_a_ring_is_where_the_beam_leaves_the_halo_across_it() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, SOL + Vector3(5000, 9000, 0))
	ship.beam.sense()
	var rings := BeamRings.rings_for(ship)
	assert_eq(rings.size(), 1)
	var frame: Transform3D = rings[0].frame
	assert_almost_eq(frame.origin, SOL + Vector3(30000, 0, 0), Vector3.ONE * 1e-3)
	assert_almost_eq(-frame.basis.z, Vector3.RIGHT, Vector3.ONE * 1e-6)
	assert_eq(rings[0].id, hyperspace.get_node("ships/Ran Beacon").ship_id)


func test_on_the_beam_the_far_beacon_is_inside_its_ring() -> void:
	# What the pilot lines up: the beacon's direction, against the ring's edge.
	var far := _beacon("Ran").global_position
	for off: Array in [[200.0, true], [3000.0, false]]:
		var ship := Build.starfury(galaxy, hyperspace, null, SOL + Vector3(5000, off[0], 0))
		ship.beam.sense()
		var middle: Vector3 = BeamRings.rings_for(ship)[0].frame.origin
		var eye := ship.global_position
		var apart := eye.direction_to(far).angle_to(eye.direction_to(middle))
		assert_eq(apart < atan(BeamRings.RADIUS / eye.distance_to(middle)), off[1], "%d m off" % off[0])


func test_a_beacon_the_client_does_not_have_gets_no_ring() -> void:
	var ship := Build.starfury(galaxy, hyperspace, null, SOL)
	ship.beam.receive(1.0, Vector3.ZERO, PackedInt64Array([_beacon("Sol").ship_id, 999999]))
	assert_eq(BeamRings.rings_for(ship).size(), 0)


func test_every_targeting_hud_has_the_rings() -> void:
	var hud: Control = load("res://ui/hud/targeting_hud.tscn").instantiate()
	add_child_autofree(hud)
	assert_not_null(hud.get_node_or_null("BeamRings") as BeamRings)
