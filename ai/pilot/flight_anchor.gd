class_name FlightAnchor
extends RefCounted
## What an NPC pilot's points are relative to: a carrier under way, a gate on rails, a
## body of its system (beside), or nothing (system space). Once it is gone, they stay where they last were.

## Its frame (PatrolRoute.anchor_frame) as of the last refresh.
var frame := Transform3D()

var _node: WeakRef = null
var _where: WeakRef = null  # The System of _body.
var _body: StringName


func _init(anchor: Node3D = null) -> void:
	if anchor:
		_node = weakref(anchor)
		frame = PatrolRoute.anchor_frame(anchor)


## Points relative to [param body] of [param where] (System.body_at), world axes.
static func beside(where: System, body: StringName) -> FlightAnchor:
	var anchor := FlightAnchor.new()
	anchor._where = weakref(where)
	anchor._body = body
	anchor.refresh()
	return anchor


## What it is, or null: nothing, a body, or gone.
func node() -> Node3D:
	var n: Node3D = _node.get_ref() if _node else null
	return n if n and n.is_inside_tree() else null


## Its frame as it is now.
func refresh() -> Transform3D:
	var now := node()
	if now:
		frame = PatrolRoute.anchor_frame(now)
	var where := _system()
	if where:
		frame = Transform3D(Basis(), where.body_position(_body))
	return frame


## What to hold still against, flying [param ship]: its own velocity
## (a carrier under way, or Babylon 5 on rails: motion_velocity, since a
## kinematic body's own reads zero), else what "stopped" means where the ship
## is (Ship.reference_velocity; star systems step 4).
func velocity(ship: Ship) -> Vector3:
	var body := node() as RigidBody3D
	if body:
		if body is Ship:
			return (body as Ship).motion_velocity()
		# A gate on rails (NpcTravel's approach point): its rails' velocity, as
		# Ship.motion_velocity; a kinematic body's own lags a step.
		return NpcTravel.gate_velocity(body) if body is SpaceObject else body.linear_velocity
	var where := _system()
	return where.body_velocity(_body) if where else ship.reference_velocity()


func _system() -> System:
	return _where.get_ref() if _where else null
