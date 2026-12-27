class_name Manoeuvre
extends RefCounted
## What an NPC pilot is flying, other than a plain route: one small class each, holding
## its own state. AiPilot keeps the current one; starting another drops it, state and all.
## Which to fly is the trees' choice, through AiPilot's methods.


## [throttle, rotation throttle] for [param ship] until it steers again (AiPilot.steer).
func steer(_ship: Ship) -> Array[Vector3]:
	return [Vector3.ZERO, Vector3.ZERO]


## The point it flies to (system space), or Vector3.INF for one that has none.
func target() -> Vector3:
	return Vector3.INF


## Whether its pilot turns away from a vortex it drifts toward.
func keeps_out_of_vortices() -> bool:
	return true
