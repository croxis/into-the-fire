class_name Guns
extends Node3D
## A ship's guns (Ship.guns), fired together by a console's WeaponsCapability.
## Guns and turrets are numbered here, by their place in the scene, the same on
## every machine: fire events and snapshots name them so.

@export var damage := 0.0

var _list: Array[Gun] = []
var _turrets: Array[Turret] = []
var _turrets_found := false


## Whether any of its guns still works (ConsoleCapability.is_available).
func is_operational() -> bool:
	for gun in get_children():
		if gun is Gun and SystemHealth.efficiency_of(gun) > 0.0:
			return true
	return false


## Fires every gun ready at [param tick] (each has its own cooldown),
## for [param by] (Shot.sign).
func fire_at(tick: int, rewind := 0, client_tick := -1, by: Character = null) -> void:
	for gun in get_children():
		if gun is Gun:
			gun.fire_at(tick, rewind, client_tick, by)


## Every Gun under this node at any depth (a turret's too), in scene order
## (depth-first, so turret by turret): a fire event names its gun by its place
## here, the same on every machine with the same scene. A ship whose guns are
## all direct children (the Starfury) keeps the indices it had.
func list() -> Array[Gun]:
	if _list.is_empty():
		for g in find_children("*", "", true, false):
			if g is Gun:
				_list.append(g)
	return _list


## [param gun]'s place in list(), or -1.
func index_of(gun: Gun) -> int:
	return list().find(gun)


## The ship's turrets (Turret nodes under this one), in scene order: snapshots
## carry their angles in this order, the same on every machine.
func turrets() -> Array[Turret]:
	if not _turrets_found:
		_turrets_found = true
		for t in find_children("*", "", true, false):
			if t is Turret:
				_turrets.append(t)
	return _turrets


## Server: its turrets' angles for a snapshot, 2 bytes each (traverse then
## elevation per turret, about 0.0055 degrees a step); empty without turrets.
func encode_turret_angles() -> PackedByteArray:
	var out := PackedByteArray()
	var all := turrets()
	out.resize(all.size() * 4)
	for i in all.size():
		out.encode_u16(i * 4, _angle_to_u16(all[i].traverse))
		out.encode_u16(i * 4 + 2, _angle_to_u16(all[i].elevation))
	return out


## Turret angles from [param bytes] (encode_turret_angles), radians.
static func decode_turret_angles(bytes: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in range(0, bytes.size() - 1, 2):
		out.append(float(bytes.decode_u16(i)) / 65535.0 * TAU - PI)
	return out


static func _angle_to_u16(radians: float) -> int:
	return clampi(roundi((wrapf(radians, -PI, PI) + PI) / TAU * 65535.0), 0, 65535)


## Client: turns its turrets to [param angles] (a drawn snapshot), all but one a
## player on this machine is gunning (that one is predicted: TurretCapability).
func show_turret_angles(angles: PackedFloat32Array) -> void:
	var all := turrets()
	for i in mini(all.size(), angles.size() / 2):
		if all[i].gunned_here():
			continue
		all[i].traverse = angles[i * 2]
		all[i].elevation = angles[i * 2 + 1]
		all[i].show_angles()
