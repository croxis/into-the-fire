extends GutTest
## The speed bars of a helm's HUD (ui/vertical_bar.gd, ui/horizontal_bar.gd): a
## scale of speeds sliding past the speed now. They step through the speeds that
## get a line, not all 600, and draw again only when the speed shown changes.

const Vertical := preload("res://ui/velocity.tscn")
const Horizontal := preload("res://ui/x_axis_bar.tscn")


func _bar(scene: PackedScene) -> Control:
	var bar: Control = scene.instantiate()
	add_child_autofree(bar)
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.size = Vector2(94, 249)
	return bar


## Each speed with a line -> how far along the bar, going through every speed
## the bar covers, as it was drawn before.
func _marks_the_long_way(bar: Control, vertical: bool) -> Dictionary:
	var out := {}
	var now: int = bar.current_velocity
	var length: float = bar.size.y if vertical else bar.size.x
	var each: float = length / (bar.displayAbove + bar.displayBelow)
	var speeds := range(now + bar.displayAbove, now - bar.displayBelow, -1) if vertical \
			else range(now - bar.displayBelow, now + bar.displayAbove, 1)
	var along := 0.0
	for speed: int in speeds:
		along += each
		if speed % bar.displayStepText == 0 or speed % bar.displayStepSmallLines == 0:
			out[speed] = along
	return out


func _assert_same_marks(bar: Control, vertical: bool) -> void:
	for speed in [0, 1, -1, 19, 20, 21, 99, 100, -100, -137, 299, 300, 301, -301, 1234, -20000]:
		bar.current_velocity = speed
		var wanted := _marks_the_long_way(bar, vertical)
		var got: Dictionary = bar.marks()
		assert_eq(got.keys(), wanted.keys(), "at %d m/s: the same speeds, in the same order" % speed)
		for mark: int in wanted:
			if absf(got[mark] - wanted[mark]) > 1e-9:
				fail_test("at %d m/s: %d is at %s, not %s" % [speed, mark, got[mark], wanted[mark]])


func test_each_line_is_where_it_was() -> void:
	_assert_same_marks(_bar(Vertical), true)
	_assert_same_marks(_bar(Horizontal), false)


func test_lines_that_do_not_share_a_step_with_the_numbers_are_drawn_too() -> void:
	for vertical in [true, false]:
		var bar := _bar(Vertical if vertical else Horizontal)
		bar.displayStepText = 50
		bar.displayStepSmallLines = 15
		bar.displayAbove = 210
		_assert_same_marks(bar, vertical)


func test_it_draws_again_only_when_the_speed_shown_changes() -> void:
	for scene in [Vertical, Horizontal]:
		var bar := _bar(scene)
		await wait_process_frames(2)
		var drawn := [0]
		bar.draw.connect(func() -> void: drawn[0] += 1)
		bar.current_velocity = 30
		await wait_process_frames(2)
		assert_eq(drawn[0], 1, "a new speed")
		bar.current_velocity = 30
		await wait_process_frames(2)
		assert_eq(drawn[0], 1, "the same speed")
		bar.current_velocity = 31
		await wait_process_frames(2)
		assert_eq(drawn[0], 2, "another")
