extends GutTest
## How often an NPC at a console runs its behaviour trees (OperatingConsoleState): every few
## ticks and not all on the same one, while its AiPilot steers every tick.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")
const State := preload("res://characters/operating_console_state.gd")

var galaxy: Galaxy
var system: System
var ea: Faction


func before_each() -> void:
	galaxy = Build.galaxy(self)
	system = Build.system(galaxy, "Here")
	ea = galaxy.factions.create("Earth Alliance")


## Ticks at which each of [param count] new fighter pilots thought, over [param ticks] ticks.
func _thoughts(count: int, ticks: int, per_frame := 1) -> Array[Array]:
	var out: Array[Array] = []
	for i in count:
		var fury := Build.starfury(galaxy, system, ea, Vector3(1000.0 * i, 0, 0))
		var pilot: Character = _pilot(galaxy, fury, "Pilot %d" % i)
		var thought: Array[int] = []
		_player_of(pilot).updated.connect(func(_status: int) -> void: thought.append(NetworkTime.tick))
		out.append(thought)
	# Everybody seated. Up to the tick the count starts at: a clock that jumps is a slow frame.
	await Ticks.run(State.THINK_TICKS * 2, 1000 - State.THINK_TICKS * 2)
	for thought in out:
		thought.clear()
	await Ticks.run(ticks, 1000, per_frame)
	return out


func _pilot(world: Galaxy, fury: Ship, who: String) -> Character:
	var pilot := Build.npc(world, fury, who)
	if pilot.current_console == null:
		ShipLaunch.helm_console(fury).occupy(pilot)
	return pilot


func _player_of(pilot: Character) -> BTPlayer:
	return pilot.get_node("BrainHSM/OperatingConsoleState/BTPlayer")


func test_an_npc_thinks_every_few_ticks() -> void:
	var thoughts := await _thoughts(1, 60)
	assert_between(thoughts[0].size(), 60 / State.THINK_TICKS - 1, 60 / State.THINK_TICKS + 1, "in 60 ticks: %s" % [thoughts[0]])


func test_npcs_take_turns_thinking() -> void:
	var thoughts := await _thoughts(State.THINK_TICKS, 60)
	var busiest := {}
	for thought: Array in thoughts:
		for tick: int in thought:
			busiest[tick] = busiest.get(tick, 0) + 1
	assert_gt(busiest.size(), 0, "they think")
	assert_lt(busiest.values().max(), 3, "not all on one tick: %s" % [busiest])


func test_they_still_take_turns_after_a_slow_frame() -> void:
	var thoughts := await _thoughts(State.THINK_TICKS, 60, 20)
	for thought: Array in thoughts:
		thought.clear()
	await Ticks.run(60, 1060)
	var busiest := {}
	for thought: Array in thoughts:
		for tick: int in thought:
			busiest[tick] = busiest.get(tick, 0) + 1
	assert_lt(busiest.values().max(), 3, "not all on one tick: %s" % [busiest])


## A server that runs many ticks a frame has slow frames; its NPCs must not get slow with it.
func test_a_slow_server_counts_ticks_not_frames() -> void:
	var thoughts := await _thoughts(1, 60, State.THINK_TICKS)
	assert_between(thoughts[0].size(), 60 / State.THINK_TICKS - 1, 60 / State.THINK_TICKS + 1,
			"each frame its turn comes: %s" % [thoughts[0]])


func test_an_npc_thinks_as_soon_as_it_sits_down() -> void:
	var thought: Array[int] = []
	for i in State.THINK_TICKS:
		var pilot := _pilot(galaxy, Build.starfury(galaxy, system, ea, Vector3(1000.0 * i, 500, 0)), "Pilot %d" % i)
		_player_of(pilot).updated.connect(func(_status: int) -> void: thought.append(i))
	await Ticks.run(2, 1000)
	for i in State.THINK_TICKS:
		assert_has(thought, i, "whoever's turn it is")


## Waits in the trees count the time they are given, so none of it may be lost.
func test_the_trees_are_given_all_the_time_that_passed() -> void:
	var fury := Build.starfury(galaxy, system, ea, Vector3.ZERO)
	var pilot: Character = _pilot(galaxy, fury, "Ivanova")
	await Ticks.run(State.THINK_TICKS * 2, 1000 - State.THINK_TICKS * 2)
	var brain := _player_of(pilot)
	var tree := BehaviorTree.new()
	var wait := BTWait.new()
	wait.duration = 1000.0
	tree.set_root_task(wait)
	brain.behavior_tree = tree
	await Ticks.run(60, 1000)
	assert_almost_eq(brain.get_bt_instance().get_root_task().elapsed_time, 1.0, State.THINK_TICKS / 60.0 + 0.02)
