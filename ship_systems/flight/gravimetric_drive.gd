class_name GravimetricDrive
extends Node3D
## A gravimetric drive (Centauri, Minbari; owner, 2026-12-31): it pushes the ship at its centre
## of mass and turns it, with no nozzles and nothing to see. A child of Engines, beside any
## chemical thrusters; Engines.request_thrust sets it and Ship.thrust adds it. Its strengths are
## in the ship's own frame, whatever the node's transform; its position is only where a hit
## lands on it (SystemHealth, as a thruster).

## Emitted when its health changes: Engines works out a held throttle again.
signal health_changed

## What it gives off to sensors while it pushes (ShipSensors.thrust_by_drive): a gravimetric
## signature, unlike chemical engines' EM.
@export var drive: DriveProfile = preload("res://ship_systems/drives/gravimetric.tres")

## In newtons, at full power, each way.
@export var forward_force := 0.0
@export var reverse_force := 0.0
@export var lateral_force := 0.0
@export var vertical_force := 0.0
## In newton metres, at full power: pitch, yaw, roll.
@export var torque := Vector3.ZERO
## Where chemical engines push the same way: the drive gives its all at this throttle, and they
## light above it (Engines). Ways without them use the whole throttle. Damage lowers it.
@export_range(0.1, 0.99) var chemical_from := 0.7

## The share of its strength it never drops below, even destroyed (owner, 2026-12-31): the ship
## can still turn and limp.
@export_range(0.0, 0.5) var residual := 0.05

## How well it works, 0-1 (SystemHealth).
var health := 1.0:
	set(new_health):
		var before := health
		health = clampf(new_health, 0.0, 1.0)
		if health != before:
			health_changed.emit()

## The share of its strength it gives now: its health, but never under its residual.
var output: float:
	get:
		return maxf(health, residual)

## The share of each strength it is set to, -1 to 1 per axis, signed the way it pushes or turns.
var linear_power := Vector3.ZERO
var rotation_power := Vector3.ZERO

## The force (N) and torque (N m) it gives now, in the ship's frame.
var force_vector: Vector3:
	get:
		var out := Vector3.ZERO
		for axis in 3:
			out[axis] = linear_power[axis] * max_force(axis, linear_power[axis])
		return out * output
var torque_vector: Vector3:
	get:
		return torque * rotation_power * output


## Its strength (N, undamaged) along the ship's own axis [param axis] (0 x, 1 y, 2 z), the
## [param way] of that number's sign. Forward is -z.
func max_force(axis: int, way: float) -> float:
	match axis:
		0:
			return lateral_force
		1:
			return vertical_force
		_:
			return forward_force if way < 0.0 else reverse_force


## The force (N) it can give along [param direction] (a unit vector, ship frame), as damaged as
## it is (output).
func max_force_along(direction: Vector3) -> float:
	var total := 0.0
	for axis in 3:
		total += absf(direction[axis]) * max_force(axis, direction[axis])
	return total * output
