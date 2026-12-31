class_name BayApproach
extends RefCounted
## The way into a carrier's bays: where a ship lines up, and where it goes in.

## Without a marker of its own, a bay's approach point is this far out from it (m), along
## the line from the carrier's centre through it.
const DOCK_APPROACH := 500.0
## Straight out of a launch arm (Babylon 5's cobra bays) the way is clear this far (m: the arm's
## CLEAR_WAY), and a ship this near its end may turn.
const ARM_WAY := 500.0
const CLEAR_OF_ARM := 400.0


## [approach point, bay middle] (system space) for [param carrier]'s bay nearest
## [param from] (bays: DockingPolicy.bays_of; only [param lane] when given), or
## [] when it has none. Approach points are Marker3Ds named
## Approach* in the bay's dock area, placed in the carrier's scene where a
## pilot really goes in (Babylon 5: out on +X; the Hyperion: both sides, +X and
## -X, of each of its three boxes). A marker belongs to the box nearest it; of
## the bay's own, the one on the pilot's side ([param from]) is used. Without
## one: DOCK_APPROACH out along the line from the carrier's centre through the
## bay, a guess that a hull can be in the way of.
static func to(carrier: Ship, from: Vector3, lane: Area3D = null) -> Array[Vector3]:
	var best_area: Area3D = null
	var bay := Vector3.INF
	var areas: Array[Area3D] = []
	if lane:
		areas.append(lane)
	else:
		areas = DockingPolicy.bays_of(carrier)
	for area in areas:
		for p in boxes_of(area):
			if bay == Vector3.INF or p.distance_to(from) < bay.distance_to(from):
				bay = p
				best_area = area
	if best_area == null:
		return []
	var boxes := boxes_of(best_area)
	var approach := Vector3.INF
	for marker in best_area.find_children("Approach*", "Marker3D", true, false):
		var p: Vector3 = (marker as Marker3D).global_position
		var own_box := boxes[0]
		for b in boxes:
			if b.distance_to(p) < own_box.distance_to(p):
				own_box = b
		if not own_box.is_equal_approx(bay):
			continue
		if approach == Vector3.INF or p.distance_to(from) < approach.distance_to(from):
			approach = p
	if approach == Vector3.INF:
		var out := bay - carrier.global_position
		out = out.normalized() if out.length() > 1.0 else carrier.global_basis.y.normalized()
		approach = bay + out * DOCK_APPROACH
	return [approach, bay]


## Whether [param ship], launched by an arm of [param station], has left the way out of it. Only
## straight out is it clear: the bays turn past a part of the station that doesn't.
static func is_clear_of_arm(station: Ship, ship: Ship) -> bool:
	if ship.freeze:
		return false  # Still on it.
	var from := station.global_transform.orthonormalized() * ship.left_arm_at.origin
	return ship.global_position.distance_to(from) >= CLEAR_OF_ARM


## The middles of [param area]'s shapes (its boxes), in system space.
static func boxes_of(area: Area3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for shape in area.get_children():
		if shape is CollisionShape3D:
			out.append((shape as CollisionShape3D).global_position)
	return out


## Whether [param ship]'s hull goes in at [param bay] of [param carrier]: a craft wider
## than the opening jams against the hull (a cargo shuttle, 24 m, at the Hyperion's 22 m
## bays, 2026-12-28). The opening is the bay's box seen along the way in, so make that box
## no bigger than the gap in the hull. The ship may be on its side, never at a slant. A bay
## with no box can't tell: true.
static func fits(carrier: Ship, ship: Ship, bay: Area3D) -> bool:
	var way := to(carrier, ship.global_position, bay)
	if way.is_empty():
		return true
	var hull := _hull_size(ship)
	var across := Vector2(minf(hull.x, hull.y), maxf(hull.x, hull.y))  # It goes in nose first (-Z).
	var boxes := 0
	for node in bay.get_children():
		var shape := node as CollisionShape3D
		if shape == null or not shape.shape is BoxShape3D:
			continue
		boxes += 1
		var size := (shape.shape as BoxShape3D).size
		var inward := (shape.global_basis.inverse() * (way[1] - way[0])).abs()
		var sides: Array[float] = [size.x, size.y, size.z]
		sides.remove_at(inward.max_axis_index())
		if across.x <= minf(sides[0], sides[1]) and across.y <= maxf(sides[0], sides[1]):
			return true
	return boxes == 0


## The size of the box round [param ship]'s collision shapes, in its own frame.
static func _hull_size(ship: Ship) -> Vector3:
	var box := AABB()
	var started := false
	for shape_owner in ship.get_shape_owners():
		for i in ship.shape_owner_get_shape_count(shape_owner):
			var part := ship.shape_owner_get_transform(shape_owner) \
					* ship.shape_owner_get_shape(shape_owner, i).get_debug_mesh().get_aabb()
			box = box.merge(part) if started else part
			started = true
	return box.size
