@tool
extends BTAction
## Pilot, a DOCK order, not cleared: holds off beside the nearest bay's
## approach point (AiPilot.hold_off, at a spot of its own) and asks deck
## control for a clearance, now and then every ASK_TICKS. Asking renews a
## clearance, so only an uncleared pilot asks; a granted one is acted on by the
## tree next tick (HasDockClearance). RUNNING; FAILURE when the carrier has no
## bay.

## Ticks between asks (a second).
const ASK_TICKS := 60

var _asked_at := -1
var _holding := false  # Whether the AI pilot was sent to hold off since this was entered.


func _generate_name() -> String:
	return "HoldOffForClearance"


func _enter() -> void:
	_asked_at = -1
	_holding = false


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if _asked_at >= 0 and now >= _asked_at and now - _asked_at < ASK_TICKS:
		return RUNNING
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	var ship := character.current_ship if character else null
	if carrier == null or ship == null:
		return FAILURE
	_asked_at = now
	if carrier.deck.request_dock(ship) != null:
		return RUNNING  # Cleared: the tree takes it in next tick.
	if not _holding or not character.ai_pilot.has_orders():
		if not character.ai_pilot.hold_off(carrier, ship.global_position, carrier.deck.hold_slot(ship)):
			return FAILURE
		_holding = true
		Log.log([character.name, " holding off ", carrier.name, ", number ", carrier.deck.place_in_queue(ship),
				" to dock"], Log.MessageType.INFO)
	return RUNNING
