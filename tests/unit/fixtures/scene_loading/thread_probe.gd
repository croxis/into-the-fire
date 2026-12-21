extends Node
## Test fixture: notes how its script was loaded. True if a worker pool task
## compiled it (test_scene_batch_loader). Only that test may load it: a script
## compiles once.

static var compiled_in_pool := false


static func _static_init() -> void:
	compiled_in_pool = WorkerThreadPool.get_caller_task_id() != -1
