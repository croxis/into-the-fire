@tool
extends BTAction
## Pilot, an ESCORT: flies to its place beside the charge and keeps it
## (AiPilot.escort). RUNNING; FAILURE when the charge isn't out there.


func _generate_name() -> String:
	return "KeepFormation"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := EscortDuty.held_by(character, galaxy)
	var charge := EscortDuty.charge_of(galaxy, order) if order else null
	if charge == null:
		return FAILURE
	if System.find_for(charge) != System.find_for(character.current_ship):
		if not character.ai_pilot.has_orders():
			character.ai_pilot.halt()  # Through a vortex before it: wait. Hyperspace has no autobreak.
		return RUNNING
	var place := EscortDuty.place_of(order, character.pilot_id)
	if character.ai_pilot.escorting() != charge or character.ai_pilot.escort_place() != place:
		character.ai_pilot.escort(charge, place)
		Log.log([character.name, " escorting ", charge.name], Log.MessageType.INFO)
	return RUNNING
