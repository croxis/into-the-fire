class_name FlightAnchor
extends RefCounted
## What an NPC pilot's points are relative to: a carrier under way, a gate on rails, or
## nothing (system space). Once it is gone, they stay where they last were.

## Its frame (PatrolRoute.anchor_frame) as of the last refresh.
var frame := Transform3D()

var _node: WeakRef = null


func _init(node: Node3D = null) -> void:
	if node:
		_node = weakref(node)
		frame = PatrolRoute.anchor_frame(node)


## Its frame as it is now.
func refresh() -> Transform3D:
	var node: Node3D = _node.get_ref() if _node else null
	if node and node.is_inside_tree():
		frame = PatrolRoute.anchor_frame(node)
	return frame


## What to hold still against, flying [param ship]: its own velocity
## (a carrier under way, or Babylon 5 on rails: motion_velocity, since a
## kinematic body's own reads zero), else what "stopped" means where the ship
## is (Ship.reference_velocity; star systems step 4).
func velocity(ship: Ship) -> Vector3:
	var node: Object = _node.get_ref() if _node else null
	var body := node as RigidBody3D
	if body and body.is_inside_tree():
		if body is Ship:
			return (body as Ship).motion_velocity()
		# A gate on rails (NpcTravel's approach point): its rails' velocity, as
		# Ship.motion_velocity; a kinematic body's own lags a step.
		return NpcTravel.gate_velocity(body) if body is SpaceObject else body.linear_velocity
	return ship.reference_velocity()
