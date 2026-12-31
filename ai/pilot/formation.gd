class_name Formation
extends RefCounted
## Where ships that fly beside another go, and how they keep apart (EscortFlight, and
## those that go into a vortex together). What the escorts of one ship must agree on is
## kept on that ship, as metadata.

## Escorting (owner, 2026-12-23: about 200 m off, further from a big ship):
## the room between hulls, m; how close it passes on the way to its place; the
## formation's fastest swing (rad/s: 16 m/s at 200 m) when the leader turns; and the
## leader's speed under which its way no longer says where the formation faces.
const GAP := 200.0
const PASS := 100.0
const SWING := 0.08
const SLOW := 10.0
## Places from this on are the first ones again, HIGHER metres up: for those who cover a ship that
## others may be keeping beside, as its escorts, or that has a place in the same formation itself.
const UPPER := 100
const HIGHER := 150.0
## Keeping escorts apart (apart): how far ahead it looks (s), the most it pushes (m/s).
const APART_LOOK := 5.0
const APART_PUSH := 60.0


## Place [param place] of a formation, from its leader, in the formation's frame
## (leader's way -Z): 0 to one side and slightly behind, 1 to the other, then a row
## further out, and so on. [param radii]: the leader's and the escort's size together, m.
static func offset(place: int, radii: float) -> Vector3:
	if place >= UPPER:
		return offset(place - UPPER, radii) + Vector3.UP * HIGHER
	var side := 1.0 if place % 2 == 0 else -1.0
	@warning_ignore("integer_division")
	var row := 1 + place / 2
	return Vector3(side, 0.0, 0.25).normalized() * (GAP + radii) * row


## offset of [param ship]'s place [param place] beside [param leader], the sides swapped when
## the first of its escorts to ask was on the other one: out of a vortex the formation's
## frame is new, and they would cross over.
static func offset_beside(ship: Ship, leader: Ship, place: int) -> Vector3:
	var beside := offset(place, leader.visual_radius() + ship.visual_radius())
	if not leader.has_meta(&"formation_swapped"):
		var side := (frame(leader).inverse() * (ship.global_position - leader.global_position)).x
		leader.set_meta(&"formation_swapped", side * beside.x < 0.0)
	if leader.get_meta(&"formation_swapped"):
		beside.x = -beside.x
	return beside


## Which way [param leader]'s formation faces: the way it flies, not its nose (which
## it turns about to brake), level with the system, swinging round no faster than
## SWING; as it was when it (nearly) stops, or, held facing a way by its NPC
## pilot (face: before a vortex), that way, from when it turns to it on its way in: left
## until it stopped, its escorts were still ahead and astern when the gate opened. Kept on
## the leader, one for all its escorts, or two that joined at different times could want
## the same side.
static func frame(leader: Ship) -> Basis:
	var tick := NetworkTime.tick
	var kept: Dictionary = leader.get_meta(&"formation", {})
	if kept.get("tick", -1) == tick:
		return kept.basis
	var way := leader.motion_velocity() - leader.reference_velocity()
	var basis: Basis = kept.get("basis", Basis())
	var before := basis
	var facing := _holds_facing(leader)
	var moving := way.length() > SLOW and facing == Vector3.ZERO
	if moving or facing != Vector3.ZERO or kept.is_empty():
		var ahead := way.normalized() if moving else facing if facing != Vector3.ZERO \
				else -leader.global_basis.orthonormalized().z
		var wanted := Basis.looking_at(ahead, Vector3.UP if absf(ahead.y) < 0.95 else Vector3.BACK)
		if kept.is_empty():
			basis = wanted
		else:
			var angle := basis.get_rotation_quaternion().angle_to(wanted.get_rotation_quaternion())
			var step := SWING * clampi(tick - int(kept.tick), 0, 60) * NetworkTime.ticktime
			basis = basis.slerp(wanted, minf(1.0, step / angle)) if angle > 0.0001 else wanted
	var swing := Vector3.ZERO
	if not kept.is_empty() and tick > int(kept.tick) and not basis.is_equal_approx(before):
		var turned := (basis * before.inverse()).get_rotation_quaternion()
		swing = turned.get_axis() * turned.get_angle() / ((tick - int(kept.tick)) * NetworkTime.ticktime)
	leader.set_meta(&"formation", {"tick": tick, "basis": basis.orthonormalized(), "spin": swing})
	return basis


## How fast [param leader]'s formation swings round (rad/s, about this axis): its places
## move with it, up to 20 m/s, and an escort that didn't allow for it fell 200 m behind.
static func spin(leader: Ship) -> Vector3:
	frame(leader)
	return (leader.get_meta(&"formation") as Dictionary).get("spin", Vector3.ZERO)


## The way [param leader]'s NPC pilot holds its nose, stopping at the end of its route or
## waiting there (face), or zero.
static func _holds_facing(leader: Ship) -> Vector3:
	var slow := (leader.motion_velocity() - leader.reference_velocity()).length() <= SLOW
	for c in leader.get_crew():
		if not c.is_player() and c.current_console and (c.ai_pilot.is_steady() or (slow and c.ai_pilot.is_done())):
			return c.ai_pilot.nose_way()
	return Vector3.ZERO


## The push (m/s) that keeps [param ship], wanting to move at [param wanted], apart from
## the other escorts of [param leader], and with [param from_leader] from that one too:
## away from one it would pass closer than PASS between hulls in the next
## APART_LOOK seconds.
static func apart(ship: Ship, leader: Ship, wanted: Vector3, from_leader := false) -> Vector3:
	var escorts: Dictionary = leader.get_meta(&"escorts", {})
	escorts[ship.ship_id] = weakref(ship)
	leader.set_meta(&"escorts", escorts)
	var push := Vector3.ZERO
	var others: Array = escorts.values()
	if from_leader:
		others.append(weakref(leader))
	for other: WeakRef in others:
		var fellow: Ship = other.get_ref()
		if fellow == null or fellow == ship or not fellow.is_inside_tree() \
				or System.find_for(fellow) != System.find_for(ship):
			continue
		var from := ship.global_position - fellow.global_position
		var closing := wanted - fellow.linear_velocity
		var t := clampf(-from.dot(closing) / maxf(closing.length_squared(), 0.01), 0.0, APART_LOOK)
		var clear := ship.visual_radius() + fellow.visual_radius() + PASS
		var nearest := from + closing * t
		if nearest.length() >= clear:
			continue
		var way := nearest.normalized()
		if nearest.length() < 1.0:  # Dead ahead: each to its own right.
			way = closing.cross(Vector3.UP).normalized() if absf(closing.normalized().y) < 0.9 else Vector3.RIGHT
		push += way * APART_PUSH * (1.0 - nearest.length() / clear)
	return push


## Where to head from [param from] to get to [param to] without passing within
## [param clear] of the origin (the leader; all relative to it): [param to] itself, or a
## point out to the side the way there passes on.
static func way_past(from: Vector3, to: Vector3, clear: float) -> Vector3:
	var nearest := Geometry3D.get_closest_point_to_segment(Vector3.ZERO, from, to)
	if nearest.length() >= clear or nearest.is_equal_approx(from):
		return to  # Clear, or it only gets further from here.
	var side := nearest
	if side.length() < 1.0:  # Dead ahead: any side.
		var along := (to - from).normalized()
		side = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
	return side.normalized() * clear * 1.5
