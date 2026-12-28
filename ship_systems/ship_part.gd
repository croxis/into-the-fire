class_name ShipPart
extends RefCounted
## One damageable part of a ship in words its pilot knows: "Top left main engine"
## rather than SystemHealth.label()'s "Thruster5" (#91). Usually one SystemHealth;
## a turret's guns are one part, and so are systems nothing here tells apart.
##
## Names come from where each system sits and which way it pushes, both in the
## ship's own frame, so a new ship needs no list of names. Left and right are the
## pilot's, facing the nose (-Z). A name says only what tells it from the ship's
## others of its kind: a ship with one main engine has a "Main engine".

## A place counts as off the middle, or two as apart, from this share of how far the ship's parts of the kind spread.
const APART := 0.1
## A thruster this much weaker than the strongest pushing its way is a jet, not an engine.
const JET_SHARE := 1.0 / 3.0

var name := ""
var healths: Array[SystemHealth] = []
var _kind := ""
var _at := Vector3.ZERO  # In the ship's frame.


## How much of it works, 0 to 1: its systems' points over their maximum.
func efficiency() -> float:
	var points := 0.0
	var most := 0.0
	for h in healths:
		points += h.points
		most += h.max_points
	return points / most if most > 0.0 else 0.0


## Whether none of it works any more.
func is_lost() -> bool:
	return healths.all(func(h: SystemHealth) -> bool: return h.is_destroyed())


## Every part of [param ship], each with a different name. Looks at the whole
## ship: ask once and keep it, a ship's systems don't change.
static func all_of(ship: SpaceObject) -> Array[ShipPart]:
	var parts := _unnamed(ship)
	var kinds := {}
	for part in parts:
		kinds.get_or_add(part._kind, []).append(part)
	for kind: String in kinds:
		_name(kinds[kind])
	var by_name := {}
	var out: Array[ShipPart] = []
	for part in parts:
		if by_name.has(part.name):  # Side by side and alike: one part.
			(by_name[part.name] as ShipPart).healths.append_array(part.healths)
		else:
			by_name[part.name] = part
			out.append(part)
	return out


## [param ship]'s parts with their kind and place, a turret's guns together.
static func _unnamed(ship: SpaceObject) -> Array[ShipPart]:
	var strongest := {}  # Way it pushes -> the most force of any thruster.
	for h in ship.system_healths:
		if &"max_force_vector" in h.system():
			var push: Vector3 = h.system().max_force_vector
			strongest[_way(h.system())] = maxf(strongest.get(_way(h.system()), 0.0), push.length())
	var turrets := {}
	var out: Array[ShipPart] = []
	var to_ship := ship.global_transform.affine_inverse()
	for h in ship.system_healths:
		var place := h.system()
		var turret := _turret_of(place, ship)
		if turrets.has(turret):
			(turrets[turret] as ShipPart).healths.append(h)
			continue
		var part := ShipPart.new()
		part.healths.append(h)
		if turret:
			turrets[turret] = part
			place = turret
			part._kind = "turret"
		elif place is Gun:
			part._kind = "gun"
		elif &"max_force_vector" in place:
			part._kind = _thruster_kind(place, strongest)
		else:
			part._kind = h.label()  # The launch bays.
		if place is Node3D:
			part._at = to_ship * (place as Node3D).global_position
		out.append(part)
	return out


static func _turret_of(node: Node, ship: SpaceObject) -> Turret:
	while node and node != ship:
		if node is Turret:
			return node
		node = node.get_parent()
	return null


## The axis [param thruster] pushes the ship along most, with its sign, in the
## ship's frame. By its direction, not its force: some have none.
static func _way(thruster: Node3D) -> Vector3:
	var along := ((thruster.get_parent() as Node3D).transform * thruster.transform).basis.z
	var axis := along.abs().max_axis_index()
	var way := Vector3.ZERO
	way[axis] = signf(along[axis])
	return way


static func _thruster_kind(thruster: Node3D, strongest: Dictionary) -> String:
	var way := _way(thruster)
	if way.x != 0.0:
		return "side jet"
	if way.y != 0.0:
		return "vertical jet"
	var push: Vector3 = thruster.max_force_vector
	var jet: bool = push.length() < strongest[way] * JET_SHARE
	if way == Vector3.FORWARD:
		return "forward jet" if jet else "main engine"
	return "reverse jet" if jet else "reverse engine"


## Names [param parts], all of one kind, by what tells them apart: top or bottom
## and left or right, then front or rear for those still alike.
static func _name(parts: Array) -> void:
	var box := _box(parts)
	var across := maxf(box.size.x, box.size.y)
	var alike := {}
	for part: ShipPart in parts:
		var words := PackedStringArray()
		if box.size.y > across * APART:
			_add(words, _side(part._at.y, box, Vector3.AXIS_Y, "bottom", "top"))
		if box.size.x > across * APART:
			_add(words, _side(part._at.x, box, Vector3.AXIS_X, "left", "right"))
		alike.get_or_add(" ".join(words), []).append(part)
	for place: String in alike:
		var group: Array = alike[place]
		var depth := _box(group)
		var deep := depth.size.z > maxf(across, box.size.z) * APART
		for part: ShipPart in group:
			var words := PackedStringArray()
			if deep:
				_add(words, _side(part._at.z, depth, Vector3.AXIS_Z, "front", "rear"))
			_add(words, place)
			if words.is_empty() and alike.size() > 1:
				words.append("centre")
			_add(words, part._kind)
			var text := " ".join(words)
			part.name = text[0].to_upper() + text.substr(1)


static func _add(words: PackedStringArray, word: String) -> void:
	if word != "":
		words.append(word)


## [param low] or [param high] for a place at [param at] along [param axis] of [param box], "" near its middle.
static func _side(at: float, box: AABB, axis: int, low: String, high: String) -> String:
	var off := at - box.get_center()[axis]
	if absf(off) <= box.size[axis] * APART:
		return ""
	return high if off > 0.0 else low


static func _box(parts: Array) -> AABB:
	var box := AABB((parts[0] as ShipPart)._at, Vector3.ZERO)
	for part: ShipPart in parts:
		box = box.expand(part._at)
	return box
