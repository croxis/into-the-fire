@tool
extends BTAction
## Pilot, a RAID: waits beside the beam where the prey will come past, and as it does runs
## with it down the beam, to be as fast as it is when it draws level; then the fight tree
## takes over (RaidDuty.target_for). RUNNING while it holds the order.

## Between the places two of them wait at, m.
const APART := 400.0
## The first waits this much further out, m, as a lookout: a fighter sees a braking shuttle
## only from 13 km. Until then they go by where it should be (RaidDuty.expected).
const LOOKOUT := 10_000.0
## It stops running this far short of the beacon, m.
const SHORT := 5000.0

var _running := false


func _generate_name() -> String:
	return "WaitForPrey"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := RaidDuty.held_by(character, galaxy)
	if order == null:
		return FAILURE
	var pilot := character.ai_pilot
	var ship := character.current_ship
	var prey := RaidDuty.prey_of(order, character.faction)
	var beacon: Vector3 = order.params.beacon
	var expected := RaidDuty.expected(order)
	var at: Vector3 = prey.global_position if prey else expected.at
	var velocity: Vector3 = prey.linear_velocity if prey else expected.velocity
	# Only while it still comes up: else it would start and stop a run each tick.
	if not _running and RaidDuty.comes_up(ship, at, velocity) and RaidDuty.must_run(ship, at, velocity):
		_running = true
		Log.log([character.name, " runs for ", order], Log.MessageType.INFO)
		pilot.follow_beam(beacon, SHORT)
	_running = _running and RaidDuty.comes_up(ship, at, velocity)
	if _running:
		var turned := (-ship.global_basis.z).dot(order.params.out) < -0.9
		if RaidDuty.must_burn(ship, at, velocity) or not turned:
			if not pilot.following_beam_to(beacon):
				pilot.follow_beam(beacon, SHORT)
		elif pilot.has_orders():
			pilot.follow([], false)  # Coasts, nose toward the beacon.
		return RUNNING
	if RaidDuty.keeps_pace(ship, at, velocity):
		if pilot.has_orders():
			pilot.follow([], false)  # Coasts beside it until someone sees it again.
		return RUNNING
	var out: Vector3 = order.params.out
	var side := out.cross(Vector3.RIGHT if absf(out.y) > 0.9 else Vector3.UP).normalized()
	var place := (order.params.places as Array).find(character.pilot_id)
	var spot: Vector3 = order.params.position + side * APART * (place - 1)
	if place == 0:
		spot += out * LOOKOUT
	RaidDuty.fly_along(character, order, spot)
	return RUNNING


func _exit() -> void:
	_running = false
