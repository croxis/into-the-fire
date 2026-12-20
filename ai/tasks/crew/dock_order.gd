@tool
extends BTDecorator
## Pilot, a DOCK order (deck control, 2026-11-30): runs its child (cleared: go
## in; else hold off) and, however it ends (docked, the order changed, a fight
## or a travel order took over), gives up the ship's clearance or place in the
## carrier's queue, so the next ship gets the bay.

var _carrier: WeakRef
var _ship: WeakRef


func _generate_name() -> String:
	return "DockOrder"


func _enter() -> void:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	_carrier = weakref(carrier) if carrier else null
	_ship = weakref(character.current_ship) if character and character.current_ship else null


func _tick(delta: float) -> Status:
	if _carrier == null or _carrier.get_ref() == null or _ship == null or _ship.get_ref() == null \
			or get_child_count() == 0:
		return FAILURE
	return get_child(0).execute(delta)


func _exit() -> void:
	var carrier: Ship = _carrier.get_ref() if _carrier else null
	var ship: Ship = _ship.get_ref() if _ship else null
	if carrier and is_instance_valid(carrier) and ship and is_instance_valid(ship):
		carrier.deck.release(ship)
