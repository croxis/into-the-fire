@tool
extends CharacterAction
## Pilot, in a led wing, told to hold: to its own spot about the place, and stays there; near a station, off
## that station's bay instead, as an escort waits. RUNNING; FAILURE when it wasn't told to hold. A fight
## leaves this and comes back to it.

var _sent: WingOrder  # The order the AI pilot was last sent for.


func _generate_name() -> String:
	return "HoldHere"


func _enter() -> void:
	_sent = null  # Something else may have flown the ship since.


func _tick(_delta: float) -> Status:
	var character := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	var given := WingDuty.given_to(character, galaxy)
	if given == null or ship == null or given.kind != LedWings.Order.HOLD_HERE:
		return FAILURE
	if _sent == given and character.ai_pilot.has_orders():
		return RUNNING
	_sent = given
	var order := CrewOrders.held_claim(character, galaxy)
	var station := CrewOrders.ship_by_id(galaxy, given.system, given.target_id) if given.target_id else null
	if station == null or not character.ai_pilot.hold_off(station, ship.global_position,
			EscortDuty.hold_spot(order, character.pilot_id)):
		var spot := Formation.offset(EscortDuty.place_of(order, character.pilot_id), 0.0)
		character.ai_pilot.fly_to_beside(System.find_for(ship), given.body, given.place + spot)
	Log.log([character.name, " holds in ", given.system], Log.MessageType.INFO)
	return RUNNING
