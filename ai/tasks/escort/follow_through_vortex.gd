@tool
extends BTAction
## Pilot, an ESCORT: its charge goes into a jump vortex (EscortDuty.vortex_of), so it goes
## in beside it, in its own lane and never ahead (AiPilot.thread_vortex). RUNNING from then
## until its own entry ride (RideIn waits then), also once the charge is through. FAILURE
## when the charge isn't going in, or has gone and the vortex closed first: then it
## travels alone (ChargeElsewhere). Left any way but in, it stops short.


func _generate_name() -> String:
	return "FollowThroughVortex"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	var order := EscortDuty.held_by(character, galaxy)
	if order == null or ship == null:
		return FAILURE
	var pilot := character.ai_pilot
	var charge := EscortDuty.charge_of(galaxy, order)
	var here := charge != null and System.find_for(charge) == System.find_for(ship)
	var point := EscortDuty.vortex_of(charge) if here else pilot.threading_beside()
	if point == null:
		return FAILURE
	if NpcTravel.point_open(point, NetworkTime.tick) != true:
		return RUNNING if pilot.threading_beside() == point else FAILURE  # It brakes clear of it as it closes.
	if pilot.threading_beside() != point:
		pilot.thread_vortex(point, charge, EscortDuty.place_of(order, character.pilot_id))
		Log.log([character.name, " goes in beside ", charge.name], Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	# Not when it threads alone: this task fails every tick then, before the travel tree's turn.
	if ship and not ship.entry_ride and character.ai_pilot.threading_beside():
		character.ai_pilot.stop_threading(ship)
