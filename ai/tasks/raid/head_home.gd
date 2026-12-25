@tool
extends BTAction
## Pilot, a RAID or SCOUT that is over, or too damaged to go on with one: brakes first (it
## may be racing for the gate), then back to its carrier, along the beam when that is far.
## Only near it and slow does it ask to dock (LeaveRaid): a clearance holds the carrier's
## only bay, for minutes from out there, and nobody else could launch. RUNNING on the way;
## SUCCESS when back (RaidDuty.is_back), or with the carrier gone.

var _braking := true


func _generate_name() -> String:
	return "HeadHome"


func _enter() -> void:
	_braking = true
	var character := CommanderPatrol.character_of(agent)
	if character and character.current_ship:
		character.ai_pilot.halt()


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := RaidDuty.held_or_scouting(character, galaxy)
	if order == null:
		return FAILURE
	if not order.params.has("ended") and not RaidDuty.turned_back(order, character.pilot_id):
		RaidDuty.hurt(galaxy, order, character.pilot_id)  # The rest go on without it.
	var home := RaidDuty.home_of(galaxy, order)
	if home == null or RaidDuty.is_back(character, home):
		return SUCCESS
	var ship := character.current_ship
	if _braking and (ship.linear_velocity - ship.reference_velocity()).length() > RaidDuty.SLOW:
		return RUNNING
	_braking = false
	# To beside it, not to its middle: there it would never slow down.
	RaidDuty.fly_along(character, order, home.global_position + order.params.out * RaidDuty.LEVEL)
	return RUNNING
