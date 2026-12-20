class_name TreeRunner
extends RefCounted
## Runs a LimboAI behaviour tree by hand for a test, so it decides exactly how
## many ticks pass (no BTPlayer, no frames). Tasks find their character with
## CommanderPatrol.character_of(agent), so the agent is the character.
##
## One runner keeps one tree instance, so the tasks keep their state between
## ticks, as in the game; make a new runner for a fresh tree. Timing that tasks
## do themselves (NetworkTime.tick) is the test's to set; BTCooldown and other
## SceneTree timers run in real time and do not advance here.

const DT := 1.0 / 60.0

var instance: BTInstance
var status := BT.FRESH


## A runner for [param tree] with [param agent] (usually a Character) as agent
## and owner. The blackboard is made from the tree's plan.
static func of(tree: BehaviorTree, agent: Node) -> TreeRunner:
	var runner := TreeRunner.new()
	var plan := tree.blackboard_plan if tree.blackboard_plan else BlackboardPlan.new()  # A tree built in code has none.
	var blackboard := plan.create_blackboard(agent)
	runner.instance = tree.instantiate(agent, blackboard, agent, agent)
	return runner


## Ticks the tree [param count] times, [param delta] seconds each; returns the
## last status (BT.SUCCESS, BT.FAILURE or BT.RUNNING).
func tick(count := 1, delta := DT) -> int:
	for i in count:
		status = instance.update(delta)
	return status


## Aborts the tree: running tasks are left as they are when a branch is
## interrupted (their _exit runs), as when the brain stops.
func abort() -> void:
	instance.get_root_task().abort()
	status = BT.FRESH


## The blackboard the tasks share.
func blackboard() -> Blackboard:
	return instance.get_blackboard()
