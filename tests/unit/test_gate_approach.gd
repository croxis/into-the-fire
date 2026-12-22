extends GutTest
## GateApproach (owner, 2026-12-22): with a jump gate targeted, the pilot's HUD
## shows the line to fly in along: out of the mouth, with chevrons pointing in,
## and how far off it the ship is.

var galaxy: Galaxy
var system: System
var gate: SpaceObject
var mouth: Transform3D


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	gate = Content.instantiate(&"b5:jump_gate")
	system.add_object(gate)
	gate.global_transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(500, -200, 900))
	mouth = (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()


func test_only_a_jump_gate_has_an_approach() -> void:
	assert_eq(GateApproach.mouth_of(gate), gate.get_node("VortexMouth"))
	assert_null(GateApproach.mouth_of(null))
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	autofree(station)
	assert_null(GateApproach.mouth_of(station))


func test_its_line_runs_out_of_the_side_ships_enter_by() -> void:
	# The vortex this gate makes is entered from in front of it: the end of the
	# line must be there, or the guide sends pilots into the wall.
	var drive := gate.get_component(JumpDrive) as JumpDrive
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var vortex: SpaceObject = system.get_objects().filter(
			func(o: SpaceObject) -> bool: return o.get_component(VortexHazard) != null)[0]
	var points := GateApproach.line(mouth)
	assert_almost_eq(points[0], mouth.origin, Vector3.ONE * 0.01, "from the mouth")
	assert_almost_eq(points[-1].distance_to(mouth.origin), GateApproach.LENGTH, 0.1)
	var from: Vector3 = vortex.global_transform.affine_inverse() * points[-1]
	var inward: Vector3 = vortex.global_basis.inverse() * (points[0] - points[-1]).normalized() * 300.0
	var p := VortexApproach.predict(vortex.get_component(VortexHazard), from, inward, 20.0, 60.0)
	assert_true(p.safe, "flown along, it goes safely through the mouth")


func test_it_tells_how_far_off_the_line_a_ship_is() -> void:
	var on := GateApproach.reading(mouth, mouth * Vector3(0, 0, 8000))
	assert_almost_eq(on.angle, 0.0, 0.01)
	assert_almost_eq(on.distance, 8000.0, 0.1)
	assert_eq(GateApproach.text_for(on), "APPROACH  0° off  8.0 km")
	assert_true(on.lined_up)
	var side := GateApproach.reading(mouth, mouth * Vector3(5000, 0, 0))
	assert_almost_eq(side.angle, 90.0, 0.01)
	assert_false(side.lined_up)
	var behind := GateApproach.reading(mouth, mouth * Vector3(0, 0, -60000))
	assert_almost_eq(behind.angle, 180.0, 0.01)
	assert_eq(GateApproach.text_for(behind), "APPROACH  180° off  60.0 km")


func test_every_targeting_hud_has_it() -> void:
	var hud: Control = load("res://ui/hud/targeting_hud.tscn").instantiate()
	add_child_autofree(hud)
	assert_not_null(hud.get_node_or_null("GateApproach") as GateApproach)


func test_no_way_in_while_ships_come_out() -> void:
	# A gate opened from hyperspace makes a blue exit: it throws back what flies in.
	var drive := gate.get_component(JumpDrive) as JumpDrive
	assert_true(GateApproach.may_enter(gate), "closed: it opens for whoever asks")
	drive.open(0, JumpVortex.Direction.EXIT)
	assert_false(GateApproach.may_enter(gate))
	drive.target = TimedEffect.Target.CLOSED
	assert_true(GateApproach.may_enter(gate), "closing: the next may be an entry")
	drive.open(0, JumpVortex.Direction.ENTRY)
	assert_true(GateApproach.may_enter(gate))
