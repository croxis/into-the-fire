extends GutTest
## A vortex forming (owner, 2026-12-05): a style may show a ring at the gate's
## mouth while the gate flashes, before the jump point exists (Crusade's crackling
## ring, blue or orange by direction). Drawn by the gate's VortexForming on
## drawing machines only; Babylon 5's style has none.

const RING_LENGTH := 1.0

var galaxy: Galaxy
var system: System
var gate: SpaceObject
var drive: JumpDrive
var forming: VortexForming


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = load("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	gate = Content.instantiate(&"b5:jump_gate")
	system.add_object(gate)
	drive = gate.get_component(JumpDrive)
	forming = gate.get_component(VortexForming)
	forming.use_ring(_ring_scene())


## A ring scene as a style would have: a VortexRing with a "forming" animation.
func _ring_scene() -> PackedScene:
	var ring := VortexRing.new()
	ring.name = "TestRing"
	var player := AnimationPlayer.new()
	player.name = "Animation"
	var library := AnimationLibrary.new()
	var a := Animation.new()
	a.length = RING_LENGTH
	library.add_animation(&"forming", a)
	player.add_animation_library("", library)
	ring.add_child(player)
	player.owner = ring
	var scene := PackedScene.new()
	scene.pack(ring)
	ring.free()
	return scene


func test_the_gate_has_one() -> void:
	assert_not_null(forming)


func test_nothing_before_the_gate_opens() -> void:
	forming.update_to(10.0)
	assert_null(forming.current_ring())


func test_the_ring_shows_at_the_mouth_while_the_gate_flashes() -> void:
	drive.open(0)
	forming.update_to(30.0)
	var ring := forming.current_ring()
	assert_not_null(ring)
	var mouth := drive.get_node(drive.vortex_at) as Node3D
	assert_almost_eq(ring.global_position.distance_to(mouth.global_position), 0.0, 0.01, "at the vortex's mouth")
	assert_eq(ring.shown_direction, JumpVortex.Direction.ENTRY)


func test_its_animation_fits_the_wait_for_the_vortex() -> void:
	drive.open(0)
	var half := drive.vortex_tick() / 2.0
	forming.update_to(half)
	var player := forming.current_ring().animation_player()
	assert_eq(player.current_animation, "forming")
	assert_almost_eq(player.current_animation_position, RING_LENGTH / 2.0, 0.02, "halfway to the vortex, halfway through")


func test_gone_once_the_vortex_appears() -> void:
	drive.open(0)
	forming.update_to(30.0)
	forming.update_to(float(drive.vortex_tick()))
	assert_null(forming.current_ring())


func test_an_exit_forms_in_its_own_colour() -> void:
	drive.open(0, JumpVortex.Direction.EXIT)
	forming.update_to(30.0)
	assert_eq(forming.current_ring().shown_direction, JumpVortex.Direction.EXIT)


func test_the_drives_direction_reaches_clients() -> void:
	drive.open(0, JumpVortex.Direction.EXIT)
	var copy: SpaceObject = Content.instantiate(&"b5:jump_gate")
	copy.component_state = gate.component_state
	add_child_autofree(copy)
	assert_eq((copy.get_component(JumpDrive) as JumpDrive).direction(), JumpVortex.Direction.EXIT)


func test_a_style_without_a_ring_shows_nothing() -> void:
	forming.use_ring(null)
	drive.open(0)
	forming.update_to(30.0)
	assert_null(forming.current_ring())


func test_babylon_5_has_no_ring() -> void:
	assert_null(VortexVisual.ring_of(VortexVisual.DEFAULT_STYLE))
