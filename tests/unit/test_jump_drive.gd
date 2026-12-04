extends GutTest
## JumpDrive: the server opens and closes a jump point; every machine shows it from
## the tick it started, so a client that arrives late sees it as it is now.

const OPEN_SECONDS := 2.0
const CLOSE_SECONDS := 0.5

var object: SpaceObject
var drive: JumpDrive
var effect: AnimationPlayer
var ticks_open: int
var ticks_close: int


func before_each() -> void:
	object = SpaceObject.new()
	effect = _effect()
	object.add_child(effect)
	drive = JumpDrive.new()
	drive.effect = NodePath("../Effect")
	object.add_child(drive)
	add_child_autofree(object)
	ticks_open = ceili(OPEN_SECONDS / NetworkTime.ticktime)
	ticks_close = ceili(CLOSE_SECONDS / NetworkTime.ticktime)


## An AnimationPlayer with "open" and "close", as a jump effect scene has.
func _effect() -> AnimationPlayer:
	var player := AnimationPlayer.new()
	player.name = "Effect"
	var library := AnimationLibrary.new()
	for pair in [["open", OPEN_SECONDS], ["close", CLOSE_SECONDS]]:
		var a := Animation.new()
		a.length = pair[1]
		library.add_animation(pair[0], a)
	player.add_animation_library("", library)
	return player


func test_starts_closed() -> void:
	assert_true(drive.is_closed(0))
	assert_false(drive.is_open(0))


func test_open_takes_the_effects_length() -> void:
	assert_true(drive.open(100))
	assert_false(drive.is_open(100 + ticks_open - 1), "still opening")
	assert_false(drive.is_closed(100))
	assert_true(drive.is_open(100 + ticks_open))


func test_cannot_open_twice_or_close_when_closed() -> void:
	assert_false(drive.close(10), "already closed")
	assert_true(drive.open(10))
	assert_false(drive.open(20), "already open")


func test_close_takes_the_effects_length() -> void:
	drive.open(0)
	assert_true(drive.close(500))
	assert_false(drive.is_open(500))
	assert_false(drive.is_closed(500 + ticks_close - 1), "still closing")
	assert_true(drive.is_closed(500 + ticks_close))


func test_state_carries_what_and_when() -> void:
	drive.open(42)
	var other: JumpDrive = autofree(JumpDrive.new())
	other.apply_state(drive.get_state())
	assert_eq(other.target, TimedEffect.Target.OPEN)
	assert_eq(other.since_tick, 42)


func test_shows_opening_from_its_start() -> void:
	drive.open(100)
	drive.update_to(100.0)
	assert_eq(effect.current_animation, "open")
	assert_almost_eq(effect.current_animation_position, 0.0, 0.001)


func test_late_arrival_sees_it_part_way() -> void:
	drive.open(100)
	drive.update_to(100.0 + 30)
	assert_almost_eq(effect.current_animation_position, 30 * NetworkTime.ticktime, 0.001)


func test_late_arrival_after_it_opened_sees_it_open_without_replaying() -> void:
	drive.open(100)
	drive.update_to(100.0 + ticks_open * 10)
	assert_eq(effect.assigned_animation, "open")
	assert_almost_eq(effect.current_animation_position, OPEN_SECONDS, 0.001, "at the end, not the start")


func test_does_not_restart_each_frame() -> void:
	drive.open(100)
	drive.update_to(100.0)
	effect.advance(0.5)
	drive.update_to(100.0 + 30)
	assert_almost_eq(effect.current_animation_position, 0.5, 0.001, "left to play on")


func test_nothing_shown_before_the_start_tick() -> void:
	drive.open(100)
	drive.update_to(99.0)
	assert_eq(effect.assigned_animation, "")


func test_shows_closing() -> void:
	drive.open(0)
	drive.update_to(1000.0)
	drive.close(1000)
	drive.update_to(1000.0)
	assert_eq(effect.current_animation, "close")


func test_reaches_clients_through_its_object() -> void:
	drive.open(7)
	var client := SpaceObject.new()
	client.add_child(_effect())
	var client_drive := JumpDrive.new()
	client_drive.effect = NodePath("../Effect")
	client.add_child(client_drive)
	client.component_state = object.component_state
	add_child_autofree(client)
	assert_true(client_drive.is_open(7 + ticks_open))
