@tool
extends CharacterDecorator
## Crew: takes orders by running its child (the take-orders tree,
## ai/trees/take_orders.tres). A character holding a claim looks again only
## every [member think_ticks] netfox ticks (to break off for something better):
## between thoughts it succeeds without running the tree. One holding none
## thinks every time (its tree's wait bounds how often). Counted in ticks, not
## seconds, so tests that run ticks by hand see it too. 0: think every time.

@export var think_ticks := 60


func _generate_name() -> String:
	return "ClaimObjective (every %d ticks)" % think_ticks


func _tick(delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null or get_child_count() == 0:
		return FAILURE
	# Reset here, not in _enter: a task that succeeds is entered afresh next tick.
	if CrewOrders.held_claim(character, galaxy) == null:
		looked_at = -1
	if not look_due(think_ticks):
		return SUCCESS
	return get_child(0).execute(delta)
