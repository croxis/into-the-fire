class_name FlyOrders
extends RefCounted
## Test helper: has a pilot at a helm act on the order it holds, by running the
## fly-orders tree (ai/trees/fly_orders.tres) by hand. The tree is kept on the
## character between calls, so its tasks keep their state, as in the game.

const TREE := "res://ai/trees/fly_orders.tres"


## One think: a second on (what a task waiting between asks counts in), then two
## ticks, since asking for a bay's clearance and flying in on it take one each.
## True while the pilot is flying an order.
static func fly(character: Character) -> bool:
	var runner: TreeRunner
	if character.has_meta(&"fly_orders_runner"):
		runner = character.get_meta(&"fly_orders_runner")
	else:
		runner = TreeRunner.of(load(TREE), character)
		character.set_meta(&"fly_orders_runner", runner)
	NetworkTime._tick += 60
	return runner.tick(2) == BT.RUNNING
