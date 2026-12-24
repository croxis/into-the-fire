@tool
class_name CelestialSystem
extends Resource
## A star system's bodies, as data. Ask an [Ephemeris] where they are.

@export var bodies: Array[CelestialBody] = []


func find(id: StringName) -> CelestialBody:
	for body in bodies:
		if body.id == id:
			return body
	return null


## What is wrong with the data, one line per problem; empty when it is usable.
func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	var ids := {}
	var roots := 0
	for body in bodies:
		if body == null:
			problems.append("an empty entry in bodies")
			return problems
		if body.id in ids:
			problems.append("%s: duplicate id" % body.id)
		ids[body.id] = true
		if body.parent_id == &"":
			roots += 1
	if roots == 0:
		problems.append("no root body (one body needs an empty parent_id)")
	elif roots > 1:
		problems.append("more than one root body")
	for body in bodies:
		if body.tidal_lock and (body.day_hours != 0.0 or body.axial_tilt_degrees != 0.0):
			problems.append("%s: tidally locked, it can have no day or tilt of its own" % body.id)
		if body.parent_id == &"":
			continue
		var parent := find(body.parent_id)
		if parent == null:
			problems.append("%s: unknown parent %s" % [body.id, body.parent_id])
		if body.orbit == null:
			if body.offset == Vector3.ZERO:
				problems.append("%s: has a parent but no orbit or offset" % body.id)
			elif body.mass > 0.0:
				problems.append("%s: riding at an offset, it can have no mass" % body.id)
			continue  # Rides its parent at the offset: the parent needs no mass.
		if body.offset != Vector3.ZERO:
			problems.append("%s: has both an orbit and an offset" % body.id)
		if parent != null and parent.gm() <= 0.0:
			problems.append("%s: parent %s has no mass to orbit" % [body.id, body.parent_id])
		if body.orbit.eccentricity < 0.0 or body.orbit.eccentricity >= 1.0:
			problems.append("%s: eccentricity %s is outside [0, 1)" % [body.id, body.orbit.eccentricity])
		elif body.orbit.semi_major_axis_m() <= 0.0:
			problems.append("%s: semi-major axis must be positive" % body.id)
	if problems.is_empty():
		for body in bodies:
			if _loops(body):
				problems.append("%s: its parents form a loop" % body.id)
	return problems


func _loops(body: CelestialBody) -> bool:
	var seen := {}
	var current := body
	while current != null and current.parent_id != &"":
		if current.id in seen:
			return true
		seen[current.id] = true
		current = find(current.parent_id)
	return false
