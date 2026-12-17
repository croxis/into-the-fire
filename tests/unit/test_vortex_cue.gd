extends GutTest
## VortexCue (owner, 2026-12-05): the pilot's HUD shows each open jump vortex
## nearby as its safe window, and where flying straight on crosses its mouth.

var galaxy: Galaxy
var system: System
var aircrew: Faction
var point: SpaceObject
var timeline: VortexTimeline


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	aircrew = galaxy.factions.create("Aircrew", true, false)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	point = Content.instantiate(&"b5:jump_point")
	system.add_object(point)
	timeline = point.get_component(VortexTimeline)


func _ship(at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var s: Ship = Content.instantiate(&"b5:aurora_starfury")
	s.ship_id = galaxy.ids.next_ship()
	system.add_ship(s)
	s.faction_id = aircrew.faction_id
	s.place(Transform3D(Basis(), at))
	s.linear_velocity = velocity
	return s


func test_only_whoever_flies_the_ship_gets_the_cue() -> void:
	var fighter := _ship(Vector3(0, 0, 3000))
	var pilot := fighter.spawn_crew(Character.pilot_data("Pilot", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	var cockpit := fighter.get_node("Consoles/Cockpit") as Console
	cockpit.occupy(pilot)
	assert_eq(VortexCue.flown_by(pilot), fighter)
	cockpit.vacate()
	assert_null(VortexCue.flown_by(pilot), "not at the helm")
	assert_null(VortexCue.flown_by(null))


func test_an_open_vortex_ahead_is_cued_with_a_safe_crossing() -> void:
	timeline.open(0)
	var own := _ship(Vector3(0, 0, 3000), Vector3(0, 0, -300))
	var cues := VortexCue.cues_for(own, timeline.ticks_for(&"open"))
	assert_eq(cues.size(), 1)
	assert_true(cues[0].entry)
	assert_true(cues[0].open)
	assert_almost_eq(cues[0].prediction.crosses, 10.0, 0.01)
	assert_true(cues[0].prediction.safe)
	assert_eq(cues[0].window, VortexApproach.window(point.get_component(VortexHazard), own.visual_radius()))


func test_an_opening_vortex_is_cued_already_but_not_yet_open() -> void:
	# Its ring shows where it will be; its walls and mouth do nothing yet.
	timeline.open(0)
	var cues := VortexCue.cues_for(_ship(Vector3(0, 0, 3000)), 1)
	assert_eq(cues.size(), 1)
	assert_false(cues[0].open)


func test_a_closed_or_collapsing_vortex_is_not() -> void:
	var own := _ship(Vector3(0, 0, 3000))
	assert_true(VortexCue.cues_for(own, 0).is_empty(), "never opened")
	timeline.open(0)
	timeline.close(10)
	assert_true(VortexCue.cues_for(own, 11).is_empty(), "collapsing")


func test_a_far_vortex_is_not_cued() -> void:
	timeline.open(0)
	var own := _ship(Vector3(0, 0, VortexCue.RANGE + 100.0))
	assert_true(VortexCue.cues_for(own, 1).is_empty())


func test_a_ship_inside_the_cone_is_riding_not_steering() -> void:
	timeline.open(0)
	var own := _ship(Vector3(0, 0, -2000))
	assert_true(VortexCue.cues_for(own, 1).is_empty())


func test_an_exit_is_cued_as_an_exit() -> void:
	point.get_component(JumpVortex).direction = JumpVortex.Direction.EXIT
	timeline.open(0)
	var cues := VortexCue.cues_for(_ship(Vector3(0, 0, 3000), Vector3(0, 0, -300)), 1)
	assert_false(cues[0].entry)


func test_a_turned_jump_point_is_seen_in_its_own_frame() -> void:
	point.global_transform = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(1000, 0, 0))
	timeline.open(0)
	# The mouth now faces +X; come at it from there, along -X.
	var cues := VortexCue.cues_for(_ship(Vector3(4000, 0, 0), Vector3(-300, 0, 0)), 1)
	assert_almost_eq(cues[0].prediction.crosses, 10.0, 0.01)
	assert_true(cues[0].prediction.safe)
