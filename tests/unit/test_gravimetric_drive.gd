extends GutTest
## Gravimetric drives (owner, 2026-12-31): a GravimetricDrive under Engines pushes the ship at
## its centre of mass and turns it, with no nozzles. Where the ship also has chemical engines,
## the drive takes the throttle up to `chemical_from` and they light above it.
## Fitted here to a Raider fighter: chemical engines forwards, none sideways.

const SystemScene := preload("res://systems/system_template.tscn")

const FORWARD_FORCE := 400000.0
const LATERAL_FORCE := 200000.0
const TORQUE := Vector3(1e6, 2e6, 3e6)

var ship: Ship
var engines: Node
var drive: GravimetricDrive


func before_each() -> void:
	var system: System = SystemScene.instantiate()
	add_child_autofree(system)
	ship = Content.instantiate(&"b5:raider_fighter")
	system.add_ship(ship)
	engines = ship.get_node("Engines")
	drive = GravimetricDrive.new()
	drive.name = "GravimetricDrive"
	drive.forward_force = FORWARD_FORCE
	drive.reverse_force = FORWARD_FORCE
	drive.lateral_force = LATERAL_FORCE
	drive.vertical_force = LATERAL_FORCE
	drive.torque = TORQUE
	drive.chemical_from = 0.6
	engines.add_child(drive)
	engines.calculate_thrusters()


func _burning() -> Array:
	return engines.thrusters.filter(func(t): return t.power > 0.0)


## [force, torque] the ship flies with, in its own frame.
func _push(linear: Vector3, rotation := Vector3.ZERO) -> Array[Vector3]:
	engines.request_thrust(linear, rotation)
	var basis := ship.global_basis
	var push := ship.thrust(basis * ship.center_of_mass, basis)
	return [basis.inverse() * push[0], basis.inverse() * push[1]]


func test_the_drive_is_not_one_of_the_thrusters() -> void:
	assert_false(drive in engines.thrusters)


func test_below_the_threshold_only_the_drive_pushes() -> void:
	var push := _push(Vector3(0, 0, -0.3))
	assert_eq(_burning(), [], "no flames")
	assert_almost_eq(push[0], Vector3(0, 0, -FORWARD_FORCE * 0.5), Vector3.ONE,
			"half way to the threshold, half the drive")


func test_above_the_threshold_the_chemical_engines_light() -> void:
	var chemical_full := 0.0
	for t in engines.main_thrusters:
		chemical_full += t.max_force_vector.length()
	var push := _push(Vector3(0, 0, -0.8))
	assert_gt(_burning().size(), 0)
	assert_almost_eq(-push[0].z, FORWARD_FORCE + chemical_full * 0.5, 10.0,
			"the whole drive, and half the chemical engines")


func test_where_it_has_no_chemical_engines_the_drive_takes_the_whole_throttle() -> void:
	var push := _push(Vector3(0.5, 0, 0))
	assert_almost_eq(push[0], Vector3(LATERAL_FORCE * 0.5, 0, 0), Vector3.ONE)
	assert_almost_eq(push[1], Vector3.ZERO, Vector3.ONE, "it pushes at the centre of mass")


func test_it_turns_the_ship_without_pushing_it() -> void:
	var jets := Vector3.ZERO
	engines.request_thrust(Vector3.ZERO, Vector3(0, -1, 0))
	for t in engines.thrusters:
		jets += t.torque_vector
	var push := _push(Vector3.ZERO, Vector3(0, -1, 0))
	assert_almost_eq(push[0], Vector3.ZERO, Vector3.ONE)
	assert_almost_eq(push[1].y - jets.y, -TORQUE.y, 10.0)


func test_damage_weakens_it() -> void:
	drive.health = 0.5
	assert_almost_eq(_push(Vector3(1, 0, 0))[0].x, LATERAL_FORCE * 0.5, 1.0)


func test_a_held_throttle_is_worked_out_again_when_it_is_destroyed() -> void:
	_push(Vector3(0, 0, -0.3))
	drive.health = 0.0
	var push := _push(Vector3(0, 0, -0.3))
	assert_gt(-push[0].z, 0.0, "the chemical engines take the whole throttle instead")
	assert_gt(_burning().size(), 0)


## What AI pilots and the helm's assists ask Engines about counts the drive.
func test_engines_count_it() -> void:
	var with_drive: float = engines.max_force_along(Vector3.RIGHT)
	var turning: float = engines.max_torque_about(1, 1.0)
	drive.health = 0.0
	assert_almost_eq(with_drive - engines.max_force_along(Vector3.RIGHT), LATERAL_FORCE * 0.95, 1.0, "all but its residual")
	assert_almost_eq(turning - engines.max_torque_about(1, 1.0), TORQUE.y * 0.95, 10.0)


func test_it_is_a_system_that_can_be_damaged() -> void:
	SystemHealth.equip(ship)
	var health := SystemHealth.of(drive)
	assert_not_null(health)
	health.damage(health.max_points / 2.0)
	assert_almost_eq(drive.health, 0.5, 0.001)


func test_a_drive_alone_keeps_the_ship_operational() -> void:
	for t in engines.thrusters:
		t.health = 0.0
		var h := SystemHealth.of(t)
		if h:
			h.damage(h.max_points)
	assert_true(engines.is_operational())


## A failing drive hands the throttle over bit by bit: nearly dead is not worse than dead.
func test_a_nearly_dead_drive_holds_the_chemical_engines_back_less() -> void:
	drive.health = 0.0
	var dead: float = -_push(Vector3(0, 0, -0.5))[0].z
	drive.health = 0.05
	assert_almost_eq(-_push(Vector3(0, 0, -0.5))[0].z, dead, dead * 0.1)


func test_the_hud_names_it_in_words() -> void:
	SystemHealth.equip(ship)
	ship.system_healths = SystemHealth.all_of(ship)
	var names := ShipPart.all_of(ship).map(func(p): return p.name)
	assert_has(names, "Gravimetric drive")


## Chemical engines off the centre of mass, that don't steer: the drive cancels their turn.
func test_it_trims_the_chemical_engines_turn() -> void:
	SystemHealth.equip(ship)
	var main: Node3D = engines.main_thrusters[0]
	main.steers = false
	main.health = 0.0  # Its pair now pushes off centre.
	main.health = 1.0
	var other: Node3D = engines.main_thrusters[1]
	other.steers = false
	other.max_force = main.max_force * 0.5
	other.calculate_vectors()
	drive.torque = Vector3(1e8, 1e8, 1e8)
	assert_lt(_push(Vector3(0, 0, -1))[1].length(), 1.0, "trimmed (N m)")
	assert_lt(engines.forward_torque(1.0).length(), 1.0)
	drive.health = 0.0
	drive.residual = 0.0
	assert_gt(_push(Vector3(0, 0, -1))[1].length(), 1000.0, "nothing left to trim with")


func test_it_trims_only_as_much_as_it_can_turn() -> void:
	var left: Vector3 = engines.trimmed(Vector3(5e6, -5e6, 1000.0))
	assert_eq(left, Vector3(4e6, -3e6, 0.0), "torque (1e6, 2e6, 3e6)")


## A destroyed drive never stops altogether (owner, 2026-12-31).
func test_destroyed_it_still_gives_its_residual() -> void:
	SystemHealth.equip(ship)
	drive.health = 0.0
	_push(Vector3(1, 0, 0), Vector3(0, 1, 0))
	assert_almost_eq(drive.force_vector, Vector3(LATERAL_FORCE * 0.05, 0, 0), Vector3.ONE)
	assert_almost_eq(drive.torque_vector, Vector3(0, TORQUE.y * 0.05, 0), Vector3.ONE)
	assert_almost_eq(engines.max_force_along(Vector3.RIGHT), LATERAL_FORCE * 0.05, 1.0)
	for t in engines.thrusters:
		t.health = 0.0
	assert_almost_eq(engines.max_torque_about(1, 1.0), TORQUE.y * 0.05, 1.0)
	assert_true(engines.is_operational(), "it can still be flown")


## NPC pilots plan with what the ship can do now, not what it could when first measured.
func test_damage_to_it_has_npcs_measure_the_ship_again() -> void:
	var before: float = Steering.accelerations(ship).lateral
	drive.health = 0.0
	assert_almost_eq(Steering.accelerations(ship).lateral, before * 0.05, before * 0.001)
