extends GutTest
## The four-pylon jump gate's sound: starts with the opening, loops its tail while
## the gate is open, stops on closing, and carries 40 km.

const GATE := preload("res://ships/jump_gates/four_pylon/jump_gate.tscn")

var gate: Node3D
var animation: AnimationPlayer


func before_each() -> void:
	gate = add_child_autofree(GATE.instantiate())
	animation = gate.get_node("JumpPointAnimation")


func _sound() -> AudioStreamPlayer3D:
	return gate.get_node_or_null("Sound") as AudioStreamPlayer3D


func _run(name: StringName, seconds: float) -> void:
	animation.play(name)
	animation.advance(0.0)
	animation.advance(seconds)


func test_loops_from_five_seconds_to_the_end() -> void:
	assert_not_null(_sound())
	if _sound() == null:
		return
	var stream := _sound().stream as AudioStreamWAV
	assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_almost_eq(float(stream.loop_begin) / stream.mix_rate, 5.0, 0.2)
	assert_almost_eq(float(stream.loop_end) / stream.mix_rate, stream.get_length(), 0.05)


func test_carries_forty_kilometres() -> void:
	assert_not_null(_sound())
	if _sound() == null:
		return
	assert_gt(_sound().max_distance, 40000.0)
	assert_eq(_sound().attenuation_model, AudioStreamPlayer3D.ATTENUATION_DISABLED)


func test_plays_on_opening_and_stops_after_closing() -> void:
	assert_not_null(_sound())
	if _sound() == null:
		return
	assert_false(_sound().playing, "silent while closed")
	_run(&"open", 0.1)
	assert_true(_sound().playing, "starts with the opening")
	animation.advance(10.0)
	assert_true(_sound().playing, "still playing once open")
	_run(&"close", 1.0)
	assert_false(_sound().playing, "stops once closed")
	_run(&"open", 0.1)
	assert_true(_sound().playing, "plays again")
	assert_eq(_sound().volume_db, 0.0, "the closing fade is undone")
