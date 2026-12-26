extends GutTest
## CharacterAction, CharacterCondition and CharacterDecorator, the bases of the
## tasks in ai/tasks/: three copies of the same code, so each test runs on all three.

const TICKS := 30

var _clock := 0


func before_each() -> void:
	_clock = NetworkTime._tick


func after_each() -> void:
	NetworkTime._tick = _clock


func _tasks() -> Array:
	return [CharacterAction.new(), CharacterCondition.new(), CharacterDecorator.new()]


func test_no_agent_finds_nothing() -> void:
	for task in _tasks():
		assert_null(task.get_character())
		assert_null(task.get_ship())
		assert_null(task.get_galaxy())


func test_a_look_is_due_at_first_then_every_so_many_ticks() -> void:
	for task in _tasks():
		NetworkTime._tick = 100
		assert_true(task.look_due(TICKS), "the first look")
		assert_false(task.look_due(TICKS), "the same tick")
		NetworkTime._tick = 129
		assert_false(task.look_due(TICKS))
		NetworkTime._tick = 130
		assert_true(task.look_due(TICKS))
		NetworkTime._tick = 159
		assert_false(task.look_due(TICKS), "counted from the last look")


func test_a_look_is_due_after_the_clock_was_set_back() -> void:
	for task in _tasks():
		NetworkTime._tick = 5000
		task.look_due(TICKS)
		NetworkTime._tick = 10
		assert_true(task.look_due(TICKS))


func test_a_look_can_be_asked_for_at_once() -> void:
	for task in _tasks():
		task.look_due(TICKS)
		task.looked_at = -1
		assert_true(task.look_due(TICKS))
