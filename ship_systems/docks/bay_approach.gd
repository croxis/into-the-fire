class_name BayApproach
extends RefCounted
## The way into a carrier's bays: where a ship lines up, and where it goes in.

## Without a marker of its own, a bay's approach point is this far out from it (m), along
## the line from the carrier's centre through it.
const DOCK_APPROACH := 500.0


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


## The middles of [param area]'s shapes (its boxes), in system space.
static func boxes_of(area: Area3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for shape in area.get_children():
		if shape is CollisionShape3D:
			out.append((shape as CollisionShape3D).global_position)
	return out
