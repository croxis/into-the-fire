class_name WorldClock
extends RefCounted
## The world's game time is the server's tick (netfox's NetworkTime.tick): it
## counts on across a save and a restart (#38), so everything kept in ticks
## (objectives' expiry, waves, jump drives) stays right, and so does Kepler
## time (System.seconds_at of the tick: orbits go on where they were).
##
## netfox has no way to start at a tick, so this sets its private state, as
## EmptyPause does after a pause. Server only: clients take the server's.


## Server: puts netfox's tick and clocks at [param tick]. Call once netfox runs
## (NetworkTime.start resets the tick to 0): entry waits for after_sync.
static func set_tick(tick: int) -> void:
	NetworkTime._tick = tick
	set_clocks((tick + 0.5) * NetworkTime.ticktime)


## Puts netfox's clocks, which run on their own, at [param time] (seconds):
## the tick to go on from (its middle, so rounding can't change it). The first
## is server time, which a client asks for once connected and netfox takes its
## tick from after a pause. The second paces the ticks, following the first:
## left ahead, it would run them at 0.8 of their speed for 5 times as long.
static func set_clocks(time: float) -> void:
	NetworkTimeSynchronizer._clock.set_time(time)
	NetworkTime._next_tick_time += time - NetworkTime._last_process_time  # Due as it was.
	NetworkTime._last_process_time = time
	NetworkTime._clock.set_time(time)


## [param tick] counted at [param from_rate] ticks a second, in ticks of the
## game's rate now (a save from a server with another tickrate).
static func at_rate(tick: int, from_rate: int) -> int:
	if from_rate <= 0 or from_rate == NetworkTime.tickrate:
		return tick
	return roundi(float(tick) * NetworkTime.tickrate / from_rate)
