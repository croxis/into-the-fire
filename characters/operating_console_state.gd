extends LimboState
## An NPC at a console: runs the behaviour trees of its console's capabilities
## (Console.occupy). The trees only decide, so they think every THINK_TICKS and
## NPCs take turns; AiPilot steers by what they decided more often (AiPilot.input_at,
## Character._apply_input). Thinking on every physics frame was the largest cost
## of hosting on a Steam Deck (2026-12-26).

## Netfox ticks from one thought to the next: 20 a second. At 6, some raids did far less
## damage: their pilots time a run at a cargo ship (WaitForPrey, test_raid_flight.gd).
const THINK_TICKS := 3

@onready var bt_player: BTPlayer = $BTPlayer
## Ticks since the last thought, the tick that was counted to, and the time the
## trees have not been told of yet.
var _waited := 0
var _counted_to := 0
var _untold := 0.0


func _setup() -> void:
	bt_player.behavior_tree_finished.connect(_on_tree_finished)


func _enter() -> void:
	Log.detail(Log.Category.CREW, [agent, "hsm entering operating console"], Log.MessageType.QUESTION)
	var character: Character = agent
	var console: Console = character.current_console
	bt_player.restart()
	bt_player.active = true
	# The first thought at once; what is over sets whose turn it is from then on.
	_waited = THINK_TICKS + character.pilot_id % THINK_TICKS
	_counted_to = NetworkTime.tick
	_untold = 0.0
	
	# Something went wrong
	if console == null or console.capabilities.size() == 0:
		Log.log(["Error going to console: ", agent], Log.MessageType.WARNING)
		dispatch(&"leave_console")
	
	for capability in console.capabilities:
		blackboard.set_var("cap_" + capability.name, capability)
	Log.detail(Log.Category.CREW, [agent, "hsm entered operating console"], Log.MessageType.SUCCESS)


func _on_tree_finished(status: int) -> void:
	if status == BTTask.SUCCESS:
		get_root().dispatch(&"console_success")
	elif status == BTTask.FAILURE:
		get_root().dispatch(&"console_failure")


## Counts ticks, not frames: a server too slow for one tick a frame has NPCs as quick
## as any other. At least one a frame, for a clock that stands still or was set back.
func _update(delta: float) -> void:
	_waited += maxi(NetworkTime.tick - _counted_to, 1)
	_counted_to = NetworkTime.tick
	_untold += delta
	var every := maxi(THINK_TICKS, agent.current_ship.step_ticks if agent.current_ship else 1)
	if _waited < every:  # No sooner than its ship flies again (Ship.step_ticks).
		return
	_waited %= every  # Not 0: after a slow frame they would all think at once from then on.
	var passed := _untold
	_untold = 0.0
	if bt_player.behavior_tree:
		bt_player.update(passed)


func _exit() -> void:
	bt_player.set_active(false)
