@tool
extends CharacterAction
## Pilot, in a led wing, told to cover a ship other than the leader's: keeps beside it, over any escorts
## it has (Formation.UPPER), or off the bay of the station it is at or near. RUNNING; FAILURE without one.
## It doesn't follow it into a vortex: gone from the system, the order is over (LedWings).

## Ticks between looks for a station (half a second), which goes through all of the system's.
const LOOK_TICKS := 30

var _station: WeakRef
var _holding_for: Ship  # The station the AI pilot was sent to hold off.


func _generate_name() -> String:
	return "CoverShip"


func _enter() -> void:
	_holding_for = null


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var ship := WingDuty.covered_by(character, galaxy, WingDuty.given_to(character, galaxy))
	if ship == null:
		return FAILURE
	if look_due(LOOK_TICKS):
		var at := WingDuty.waits_at(ship)
		_station = weakref(at) if at else null
	var pilot := character.ai_pilot
	var order := CrewOrders.held_claim(character, galaxy)
	var station: Ship = _station.get_ref() if _station else null
	if station:
		if _holding_for != station or not pilot.has_orders():
			_holding_for = station
			if not pilot.hold_off(station, character.current_ship.global_position,
					EscortDuty.hold_spot(order, character.pilot_id)):
				pilot.halt()  # No bay for small craft: wait where it is.
		if ship != station:
			pilot.keep_clear_of(ship)
		return RUNNING
	_holding_for = null
	var place := Formation.UPPER + EscortDuty.place_of(order, character.pilot_id)
	if pilot.escorting() != ship or pilot.escort_place() != place:
		pilot.escort(ship, place)
		Log.log([character.name, " covers ", ship.name], Log.MessageType.INFO)
	return RUNNING
