class_name TakeOrders
extends RefCounted
## Test helper: has a character think about its orders once, by running the
## take-orders tree (ai/trees/take_orders.tres) by hand.

const TREE := "res://ai/trees/take_orders.tres"


## Runs the tree for [param character]; the objective it holds afterwards (kept,
## broken off to, or newly claimed), or null.
static func claim(character: Character, galaxy: Galaxy) -> Objective:
	TreeRunner.of(load(TREE), character).tick()
	return CrewOrders.held_claim(character, galaxy)
