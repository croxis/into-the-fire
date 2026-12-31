class_name WorldIds
extends RefCounted
## Hands out the IDs of things in one world. Galaxy owns one ([member Galaxy.ids]).
##
## IDs start at 1 so that 0 can mean "none", as with factions. They are never
## reused, and they end up in saves, so they must come from the world and not
## from static variables (which would keep counting across games and tests).

var _next_ship := 1
var _next_pilot := 1
var _next_objective := 1
var _next_led_wing := 1


func next_ship() -> int:
	_next_ship += 1
	return _next_ship - 1


func next_pilot() -> int:
	_next_pilot += 1
	return _next_pilot - 1


func next_objective() -> int:
	_next_objective += 1
	return _next_objective - 1


func next_led_wing() -> int:
	_next_led_wing += 1
	return _next_led_wing - 1


## The counters as plain data, for a save: the next ID each will hand out.
func to_data() -> Dictionary:
	return {"ship": _next_ship, "pilot": _next_pilot, "objective": _next_objective,
			"led_wing": _next_led_wing}


## Counters from [method to_data] output. A missing one starts at 1.
static func from_data(data: Dictionary) -> WorldIds:
	var ids := WorldIds.new()
	ids._next_ship = maxi(1, int(data.get("ship", 1)))
	ids._next_pilot = maxi(1, int(data.get("pilot", 1)))
	ids._next_objective = maxi(1, int(data.get("objective", 1)))
	ids._next_led_wing = maxi(1, int(data.get("led_wing", 1)))
	return ids


## Never hands out an ID below [param other]'s: a world continued from a save
## whose objects still come from its scenario (until saves keep objects, #39).
func raise_to(other: WorldIds) -> void:
	_next_ship = maxi(_next_ship, other._next_ship)
	_next_pilot = maxi(_next_pilot, other._next_pilot)
	_next_objective = maxi(_next_objective, other._next_objective)
	_next_led_wing = maxi(_next_led_wing, other._next_led_wing)
