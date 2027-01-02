@tool
extends Node3D

## The plume's colour before a thruster picks its own (the shader's default).
const DEFAULT_COLOR := Color(0.0, 0.714, 1.0)

## Emitted when which way it turns the ship, or whether it does, may have changed:
## Engines works out again which thrusters to fire for a turn.
signal turning_changed

## Emitted when its health changes: Engines works out a held throttle again, as a
## damaged main engine's pair balances against it.
signal health_changed

var max_force_vector: Vector3
var max_torque_vector: Vector3:
	set(new_torque):
		max_torque_vector = new_torque
		turning_changed.emit()
# In newtons...
@export var max_force := 0.0
## Whether it fires to turn the ship (Engines.request_thrust). Off for engines
## that can only turn it by pushing it along too (the Raider fighter's main and
## forward engines): its cold jets turn it in pairs that cancel, without drift.
@export var steers := true:
	set(new_steers):
		steers = new_steers
		turning_changed.emit()
## A gyroscope holds the ship steady against this thruster's torque: it pushes
## the ship along its line but never turns it, wherever the model puts it (a
## freighter's engine sits 10 m off its centre of mass). For engines that can't
## be placed on the axis; reaction-wheel style, no sideways force.
@export var trimmed := false
## What this engine gives off to sensors while it thrusts (ShipSensors.thrust_by_drive). Chemical
## unless the engine says otherwise.
@export var drive: DriveProfile = preload("res://ship_systems/drives/chemical.tres")
## Its plume's colour (and its light's, when set away from the default):
## Earth Alliance blue unless a ship sets its own (Raiders burn red).
@export var color := DEFAULT_COLOR:
	set(new_color):
		color = new_color
		if is_node_ready():
			_apply_color()
# How well it works, 0-1: 1 undamaged, 0 destroyed; scales its force. Set by
# its SystemHealth (consoles slice 2).
var health := 1.0:
	set(new_health):
		var before := health
		health = clamp(new_health, 0.0, 1.0)
		calculate_force()
		if health != before:
			health_changed.emit()
# Dec. percent. 0-100% is 0-1.0.
@export var power := 0.0:
	set(new_power):
		if new_power < 0.009:
			new_power = 0.0
		power = new_power
		# Helms ask every tick, mostly for what they had: the light and plume are
		# only touched when it changes.
		if power == _shown_power:
			return
		_shown_power = power
		if has_node(^"OmniLight3D"):
			$OmniLight3D.light_energy = power * 4.0
			# Off, not just dark: a light at no energy still has its shadows drawn. Those of
			# a system's idle engines took a Steam Deck from 59 fps to 20 (2026-12-27).
			$OmniLight3D.visible = power > 0.0
		calculate_force()
## The power its light and plume were last set for. NAN until the first time, so
## that one counts even at zero: the scene's plume starts shown.
var _shown_power := NAN
var requested_power := 0.0:
	set(new_power):
		if new_power < 0.0:
			new_power = 0.0
		if new_power > requested_power:
			requested_power = new_power
		if new_power == 0.0:
			requested_power = 0.0
var force_vector: Vector3:
	get:
		return max_force_vector * power * health
var torque_vector: Vector3:
	get:
		return max_torque_vector * power * health


# Called when the node enters the scene tree for the first time.
func _ready():
	calculate_vectors()
	_apply_color()


## Sets an instance parameter of the plume's shader, so each thruster has its
## own colour from one shared material.
func _apply_color() -> void:
	var plume := get_node_or_null(^"engine_plume/Armature/Skeleton3D/Circle") as GeometryInstance3D
	if plume:
		plume.set_instance_shader_parameter(&"plume_color", Vector3(color.r, color.g, color.b))
	var light := get_node_or_null(^"OmniLight3D") as OmniLight3D
	if light and color != DEFAULT_COLOR:  # Its own tint, a little paler, stays otherwise.
		light.light_color = color.lerp(Color.WHITE, 0.2)


func calculate_force() -> float:
	var force = maxf(max_force * power * health, 0.0)
	if force > 0.0:
		$engine_plume.visible = true
	else:
		$engine_plume.visible = false
	return force


func calculate_vectors() -> void:
	# https://github.com/XEonAX/PolitePonderous/blob/master/Assets/Scripts/Thruster.cs
	# In the ship's own frame (Engines' transform x ours), never from the ship's
	# world orientation: the server and a client add the same ship to the tree
	# turned differently (the server places it in its bay first), and the push
	# must come out the same on both, or own-ship prediction disagrees with the
	# server on every tick of a turn.
	var spaceship: RigidBody3D = get_parent().get_parent()
	var in_ship: Transform3D = (get_parent() as Node3D).transform * transform
	var along := in_ship.basis.z  # Which way it pushes: (right, up, forward) in the ship's frame.
	max_force_vector = along * max_force
	max_torque_vector = Vector3.ZERO if trimmed else (in_ship.origin - spaceship.center_of_mass).cross(along) * max_force
