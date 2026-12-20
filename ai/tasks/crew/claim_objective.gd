@tool
extends BTDecorator
## Crew: takes orders by running its child (the take-orders tree,
## ai/trees/take_orders.tres). A character holding a claim looks again only
## every [member think_ticks] netfox ticks (to break off for something better):
## between thoughts it succeeds without running the tree. One holding none
## thinks every time (its tree's wait bounds how often). Counted in ticks, not
## seconds, so tests that run ticks by hand see it too. 0: think every time.

@export var think_ticks := 60

var _thought_at := -1  # Kept across passes: a task that succeeds is entered afresh next tick.


func _generate_name() -> String:
	return "ClaimObjective (every %d ticks)" % think_ticks


func _tick(delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null or get_child_count() == 0:
		return FAILURE
	var now := NetworkTime.tick
	if think_ticks > 0 and _thought_at >= 0 and now >= _thought_at and now - _thought_at < think_ticks \
			and CrewOrders.held_claim(character, galaxy):
		return SUCCESS
	_thought_at = now
	return get_child(0).execute(delta)
