@tool
extends CharacterAction
## Pilot, docking, stopped at the bay's approach point: the slow way in. DockingPolicy
## takes the ship in and completes the order; RUNNING until then. FAILURE when it is no
## longer docking.
##
## The clearance is renewed once, as this starts: a cargo shuttle takes longer than a
## clearance lasts to line up and go in, and turned back just short of the bay, for good
## (2026-12-23). Only once, so a pilot that gets stuck still loses the bay.


func _generate_name() -> String:
	return "DockIn"


func _enter() -> void:
	var ship := get_ship()
	var docking := get_character().ai_pilot.docking() if ship else null
	if docking == null:
		return
	docking.stage = BayDocking.Stage.IN
	var carrier := docking.carrier()
	if carrier:
		carrier.deck.request_dock(ship)


func _tick(_delta: float) -> Status:
	var character := get_character()
	return RUNNING if character and character.ai_pilot.docking() else FAILURE
