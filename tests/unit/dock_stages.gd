class_name DockStages
extends RefCounted
## Test helper: leads a pilot told to dock (AiPilot.dock) through the stages of docking,
## for tests that give it no DOCK order: the docking tree's own tasks, ticked as often as
## a console's trees are.

const THINK_TICKS := preload("res://characters/operating_console_state.gd").THINK_TICKS


## Until [param pilot] is gone (docked), from now on.
static func lead(pilot: Character) -> void:
	var way_in := BTSequence.new()
	for task: String in ["fly_to_bay", "stop_at_bay", "dock_in"]:
		way_in.add_child(load("res://ai/tasks/crew/%s.gd" % task).new())
	var tree := BehaviorTree.new()
	tree.root_task = way_in
	var runner := TreeRunner.of(tree, pilot)
	var think := func(_dt: float, tick: int) -> void:
		if tick % THINK_TICKS == 0:
			runner.tick()
	NetworkTime.after_tick.connect(think)
	pilot.tree_exiting.connect(func() -> void: NetworkTime.after_tick.disconnect(think), CONNECT_ONE_SHOT)
