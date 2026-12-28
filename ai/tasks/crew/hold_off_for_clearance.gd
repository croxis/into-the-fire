@tool
extends CharacterAction
## Pilot, a DOCK order, not cleared (or no longer: DeckControl._take_back): holds
## off beside the nearest bay's approach point (AiPilot.hold_off, at a spot of its own) and asks deck
## control for a clearance, now and then every ASK_TICKS. Asking renews a
## clearance, so only an uncleared pilot asks; a granted one is acted on by the
## tree the next time it thinks (HasDockClearance). RUNNING; FAILURE when the carrier has no
## bay.

## Ticks between asks (a second).
const ASK_TICKS := 60

var _holding := false  # Whether the AI pilot was sent to hold off since this was entered.


func _generate_name() -> String:
	return "HoldOffForClearance"


func _enter() -> void:
	looked_at = -1
	_holding = false


func _tick(_delta: float) -> Status:
	if not look_due(ASK_TICKS):
		return RUNNING
	var character := get_character()
	var galaxy := get_galaxy()
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	var ship := get_ship()
	if carrier == null or ship == null:
		return FAILURE
	if carrier.deck.request_dock(ship) != null:
		return RUNNING  # Cleared: the tree takes it in when it thinks next.
	if not _holding or not character.ai_pilot.has_orders():
		if not character.ai_pilot.hold_off(carrier, ship.global_position, carrier.deck.hold_slot(ship)):
			return FAILURE
		_holding = true
		Log.log([character.name, " holding off ", carrier.name, ", ", carrier.deck.ships_ahead(ship),
				" to dock before it"], Log.MessageType.INFO)
	return RUNNING
