@tool
extends CharacterAction
## Pilot, an NPC who leads a wing on a patrol (WingMissions.leads_patrol): flies its route round the base,
## looping, the others beside it. RUNNING; FAILURE for anyone else, or with the base gone. A fight leaves
## this and comes back to it.

var _mission_id := 0  # Kept across entries (a fight leaves and re-enters).


func _generate_name() -> String:
	return "FlyWingPatrol"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null or not galaxy.led_wings.missions.leads_patrol(character):
		_mission_id = 0
		return FAILURE
	var mission := galaxy.led_wings.missions.of(galaxy.led_wings.led_by(character.pilot_id))
	if _mission_id != mission.id or not character.ai_pilot.has_orders():
		var patrol := CrewOrders.patrol_of(galaxy, mission)
		if patrol.is_empty():
			return FAILURE
		character.ai_pilot.follow(patrol["route"], true, patrol["anchor"])
		_mission_id = mission.id
		Log.log([character.name, " leads ", mission], Log.MessageType.INFO)
	return RUNNING
