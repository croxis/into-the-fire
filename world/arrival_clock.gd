class_name ArrivalClock
extends RefCounted
## Where one of a world's ScenarioArrivals, or a side's raids, has got to (WorldState.arrivals):
## kept in saves, so a reload neither delays the next nor reuses a name.

## The server tick the next ship is due.
var next_tick := 0
## How many have come so far.
var made := 0


func _init(due := 0, so_far := 0) -> void:
	next_tick = due
	made = so_far
