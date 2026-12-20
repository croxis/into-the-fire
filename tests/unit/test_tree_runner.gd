extends GutTest
## TreeRunner (test helper): ticks a behaviour tree by hand and keeps its state.

## A quarter second is exact in floating point, so the count of ticks is too.
const QUARTER := 0.25


func _wait_tree(seconds: float) -> BehaviorTree:
	var wait := BTWait.new()
	wait.duration = seconds
	var tree := BehaviorTree.new()
	tree.root_task = wait
	return tree


func test_a_tree_keeps_running_until_its_time_is_up() -> void:
	var agent := Node.new()
	add_child_autofree(agent)
	var runner := TreeRunner.of(_wait_tree(1.0), agent)
	# The first tick starts the wait without adding time to it.
	assert_eq(runner.tick(3, QUARTER), BT.RUNNING, "half a second in")
	assert_eq(runner.tick(1, QUARTER), BT.RUNNING, "one tick short")
	assert_eq(runner.tick(1, QUARTER), BT.SUCCESS, "state was kept between ticks")


func test_abort_starts_the_tree_over() -> void:
	var agent := Node.new()
	add_child_autofree(agent)
	var runner := TreeRunner.of(_wait_tree(1.0), agent)
	runner.tick(3, QUARTER)
	runner.abort()
	assert_eq(runner.status, BT.FRESH)
	assert_eq(runner.tick(4, QUARTER), BT.RUNNING, "waits the whole time again")
	assert_eq(runner.tick(1, QUARTER), BT.SUCCESS)
