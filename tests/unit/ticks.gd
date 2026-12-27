extends RefCounted
## Runs netfox ticks by hand, so a test decides exactly how many happen.
##
## The game simulates on NetworkTime's signals (netcode slice N2): characters
## hand input to helms in before_tick, ships fly in on_tick, ZoneStepper steps
## zone physics in after_tick. NetworkTime itself isn't running in tests.
##
## A physics frame passes after each tick, as in the game. It also gives the
## engine's worker threads time to finish with Jolt's jobs (zones/CLAUDE.md).

const DT := 1.0 / 60.0


## Runs [param count] ticks from [param first_tick]. The game's clock (NetworkTime.tick)
## reads each tick while it runs, as in the game, and is put back afterwards: code that
## reads it and code given the tick must agree on where a moving gate is.
##
## [param per_frame] ticks between physics frames: more makes long flights
## quicker to test (as when a game frame runs several ticks).
##
## The environment's QUIET_TICKS slows systems without a player, as the game does
## (ZoneStepper.quiet_ticks). Without it a test's worlds run every tick.
static func run(count: int, first_tick := 0, per_frame := 1) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var clock: int = NetworkTime._tick
	var quiet := OS.get_environment("QUIET_TICKS").to_int()
	if quiet > 1:
		for stepper: ZoneStepper in tree.get_nodes_in_group(ZoneStepper.GROUP):
			stepper.quiet_ticks = quiet
	for i in count:
		NetworkTime._tick = first_tick + i
		NetworkTime.before_tick.emit(DT, first_tick + i)
		NetworkTime.on_tick.emit(DT, first_tick + i)
		NetworkTime.after_tick.emit(DT, first_tick + i)
		if (i + 1) % per_frame == 0 or i == count - 1:
			await tree.physics_frame
	NetworkTime._tick = clock


## Waits until [param done] returns true, for at most [param seconds] of real time;
## false if it ran out. For what the simulation doesn't drive: sockets, threads, other
## processes. tests/run.sh runs frames as fast as the machine can (--fixed-fps), so
## there "300 frames" or GUT's wait_until(..., 5.0) can be over in a few milliseconds.
static func until_real(done: Callable, seconds: float) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var deadline := Time.get_ticks_msec() + roundi(seconds * 1000.0)
	while not done.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		OS.delay_msec(1)  # Leaves the processor to whoever we wait for.
		await tree.physics_frame
	return true
