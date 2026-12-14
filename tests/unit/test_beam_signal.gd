extends GutTest
## How well a ship receives the beam it flies along (hyperspace slice 2 step 3,
## owner 2026-12-13): the server works it out (BeamSense) and tells only the
## pilot, and their HUD shows it (BeamCue): a circle straight ahead, and an
## arrow toward the beam's middle while the signal is below 90%.

const RAN := Vector3.ZERO
const SOL := Vector3(-100000, 0, 0)
const MIDDLE := Vector3(-50000, 0, 0)

var galaxy: Galaxy
var normal: System
var hyperspace: System


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	normal = _system("Ran", RAN)
	_system("Sol", SOL)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)


func _system(title: String, point: Vector3) -> System:
	var s: System = load("res://systems/system_template.tscn").instantiate()
	s.display_name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	return s


func _starfury(zone: System, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	return ship


# --- The signal ----------------------------------------------------------------

func test_the_signal_falls_off_from_the_middle_of_the_beam() -> void:
	assert_eq(TachyonBeams.strength_at(0.0, 1.0), 1.0)
	assert_almost_eq(TachyonBeams.strength_at(300.0, 1.0), 0.9, 1e-6)
	assert_almost_eq(TachyonBeams.strength_at(900.0, 1.0), 0.5, 1e-6)
	assert_gt(TachyonBeams.strength_at(2999.0, 1.0), 0.0)
	assert_eq(TachyonBeams.strength_at(3001.0, 1.0), 0.0, "cut off past 3 km")


func test_a_ship_senses_the_beam_and_which_way_its_middle_is() -> void:
	var ship := _starfury(hyperspace, MIDDLE + Vector3(0, 900, 0))
	ship.beam.sense()
	assert_almost_eq(ship.beam.strength, 0.5, 1e-6)
	assert_almost_eq(ship.beam.toward, Vector3.DOWN, Vector3.ONE * 1e-6)


func test_off_the_beam_there_is_nothing() -> void:
	var ship := _starfury(hyperspace, MIDDLE + Vector3(0, 900, 0))
	ship.beam.sense()
	ship.place(Transform3D(Basis(), MIDDLE + Vector3(0, 3500, 0)))
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)
	assert_eq(ship.beam.toward, Vector3.ZERO, "no direction given away either")


func test_no_tachyon_sensor_no_signal() -> void:
	var ship := _starfury(hyperspace, MIDDLE)
	ship.sensor = ship.sensor.duplicate()
	ship.sensor.tachyon_sensitive = 0.0
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)


func test_normal_space_has_no_beams() -> void:
	var ship := _starfury(normal, MIDDLE)
	ship.beam.sense()
	assert_eq(ship.beam.strength, 0.0)


func test_flying_senses_it() -> void:
	var ship := _starfury(hyperspace, MIDDLE)
	for tick in BeamSense.INTERVAL_TICKS:
		ship._rollback_tick(1.0 / 60.0, tick, true)
	assert_gt(ship.beam.strength, 0.9)


func test_with_any_signal_the_beacons_at_both_ends_are_detected() -> void:
	var ship := _starfury(hyperspace, MIDDLE + Vector3(0, 2900, 0))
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
		var ship := _starfury(zone, MIDDLE)
		var pilot := ship.spawn_crew(Character.pilot_data("Pilot", 0, 0, galaxy.ids.next_pilot()))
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
	var ship := _starfury(hyperspace, MIDDLE)
	ship.place(Transform3D(Basis(Vector3.UP, 1.0), MIDDLE))
	var glass := GlassSurface.new(ship.get_node("AuoraStarfuryWindow"), Vector2(512, 512))
	glass.look_from(Transform3D(Basis(Vector3.FORWARD, PI / 2.0), MIDDLE))  # Rolled right.
	assert_almost_eq(glass.across(Vector3.DOWN), Vector2.RIGHT, Vector2.ONE * 1e-5)


func test_every_targeting_hud_has_it() -> void:
	var hud: Control = load("res://ui/hud/targeting_hud.tscn").instantiate()
	add_child_autofree(hud)
	assert_not_null(hud.get_node_or_null("BeamCue") as BeamCue)
