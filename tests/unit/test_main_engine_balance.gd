extends GutTest
## A damaged main engine must not turn the ship on a forward burn (issue #92, owner
## 2026-12-28). Its partner, the main engine on the far side of the ship's centre
## line (the Starfury's diagonal: x and y both negated), runs only as far as the
## weaker of the two can push, so the pair pushes equally and cancels its turn.
## Engines.request_thrust does it, for every ship; max_force_along reports what is
## left. The exact percentage is for tuning later: these tests assert the shape.

const SystemScene := preload("res://systems/system_template.tscn")
const Ticks := preload("res://tests/unit/ticks.gd")

var system: System


func before_each() -> void:
	system = SystemScene.instantiate()
	add_child_autofree(system)


func _starfury() -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.transform = Transform3D(Basis(), Vector3.ZERO)
	system.add_ship(ship)
	return ship


func _damage_half(thruster: Node, share: float) -> void:
	var h := SystemHealth.of(thruster)
	h.damage(h.max_points * (1.0 - share))


## Full forward burn: the Starfury's main engines are Thruster5 to Thruster8.
func _burn_forward(engines: Node) -> void:
	engines.request_thrust(Vector3(0, 0, -1), Vector3.ZERO)


func test_one_half_health_main_engine_leaves_a_forward_burn_straight() -> void:
	var ship := _starfury()
	var engines: Node = ship.get_node("Engines")
	var scale: float = engines.get_node("Thruster5").max_torque_vector.length()
	_damage_half(engines.get_node("Thruster5"), 0.5)
	_burn_forward(engines)
	assert_lt(engines.torque_force.length(), scale * 0.001, "net torque (N m) of the burn")
	assert_almost_eq(engines.get_node("Thruster8").power, 0.5, 0.001, "its mirror partner runs as far as the damaged one pushes")
	assert_almost_eq(engines.get_node("Thruster5").power, 1.0, 0.001, "the damaged one runs as asked")
	assert_almost_eq(engines.get_node("Thruster6").power, 1.0, 0.001, "a healthy pair stays at full")
	assert_almost_eq(engines.get_node("Thruster7").power, 1.0, 0.001, "a healthy pair stays at full")


func test_the_forward_thrust_of_a_damaged_pair_is_less_than_full() -> void:
	var ship := _starfury()
	var engines: Node = ship.get_node("Engines")
	_burn_forward(engines)
	var full: float = -engines.linear_force.z
	_damage_half(engines.get_node("Thruster5"), 0.5)
	_burn_forward(engines)
	var got: float = -engines.linear_force.z
	assert_lt(got, full * 0.999, "forward thrust (N) with one main engine at half health")
	assert_gt(got, full * 0.5, "still most of it")


func test_both_engines_of_a_damaged_pair_are_capped_to_the_lower_health() -> void:
	var ship := _starfury()
	var engines: Node = ship.get_node("Engines")
	var scale: float = engines.get_node("Thruster5").max_torque_vector.length()
	_damage_half(engines.get_node("Thruster5"), 0.5)
	_damage_half(engines.get_node("Thruster8"), 0.25)
	_burn_forward(engines)
	var five: Node = engines.get_node("Thruster5")
	var eight: Node = engines.get_node("Thruster8")
	assert_almost_eq(five.power * five.health, 0.25, 0.001, "pushes as much as the weaker engine")
	assert_almost_eq(eight.power * eight.health, 0.25, 0.001, "pushes as much as the weaker engine")
	assert_lt(engines.torque_force.length(), scale * 0.001, "net torque (N m) of the burn")


func test_max_force_along_reports_the_balanced_total() -> void:
	var ship := _starfury()
	var engines: Node = ship.get_node("Engines")
	var full: float = engines.max_force_along(Vector3.FORWARD)
	_damage_half(engines.get_node("Thruster5"), 0.5)
	_burn_forward(engines)
	var balanced: float = engines.max_force_along(Vector3.FORWARD)
	assert_almost_eq(balanced, -engines.linear_force.z, 1.0, "what a full burn really gives")
	assert_lt(balanced, full * 0.999, "less than it was")


func test_a_held_throttle_rebalances_when_an_engine_is_damaged() -> void:
	# Engines skips a request it already has: a health change must not leave the
	# old balance in place.
	var ship := _starfury()
	var engines: Node = ship.get_node("Engines")
	_burn_forward(engines)
	assert_almost_eq(engines.get_node("Thruster8").power, 1.0, 0.001)
	_damage_half(engines.get_node("Thruster5"), 0.5)
	_burn_forward(engines)
	assert_almost_eq(engines.get_node("Thruster8").power, 0.5, 0.001, "rebalanced at the same throttle")


func test_the_pairs_are_the_diagonal_main_engines() -> void:
	var engines: Node = _starfury().get_node("Engines")
	assert_eq(engines.main_partner(engines.get_node("Thruster5")), engines.get_node("Thruster8"))
	assert_eq(engines.main_partner(engines.get_node("Thruster6")), engines.get_node("Thruster7"))
	assert_eq(engines.main_partner(engines.get_node("Thruster")), null, "a reverse thruster has none")


func test_autospin_takes_most_of_the_spin_an_uneven_burn_gives() -> void:
	# Unpaired engines turn the ship on a forward burn (Thruster5 at 90% health,
	# Thruster8 moved off its place so it has no partner). Autospin cancels the
	# uneven engines' torque as a feed-forward, so the spin it leaves is a small share
	# of the spin without it. Not all of it: the steering jets also turn a second axis,
	# and the PIDs have no integral term (ship_systems/workstations/helm.gd).
	var stepper := ZoneStepper.new()
	add_child_autofree(stepper)
	stepper.add_zone(system)
	var spin := {}
	for autospin in [false, true]:
		var ship := _starfury()
		var engines: Node = ship.get_node("Engines")
		_damage_half(engines.get_node("Thruster5"), 0.9)
		var moved := engines.get_node("Thruster8") as Node3D
		moved.position.x += 0.6  # Past PAIR_REACH: no partner, so its push turns the ship.
		moved.calculate_vectors()
		engines.calculate_thrusters()
		var helm := (ship.get_node("Consoles/Cockpit") as Console).get_capability(HelmCapability) as HelmCapability
		helm.autospin = autospin
		for i in 300:
			helm.throttle = Vector3(0, 0, -1)
			await Ticks.run(1, i)
		spin[autospin] = ship.angular_velocity.length()
		ship.free()
	assert_gt(spin[false], 0.1, "the uneven burn turns it without autospin (rad/s)")
	assert_lt(spin[true], spin[false] * 0.2, "autospin takes most of the spin (rad/s): %s" % spin[true])
