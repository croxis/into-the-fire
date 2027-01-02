class_name ShipSensors
extends RefCounted
## What a ship gives off to others' sensors and whether a sensor picks a ship
## up (fog of war). Functions only, no state: Ship keeps its outputs, its cached
## visual radius and its detected_ships, and calls these.


## What a ship gives off with [param thrust_by_drive] (DriveProfile to newtons, see
## thrust_by_drive): its base plus each drive's share, as (EM, neutrino, gravimetric).
static func emissions(em_base: float, neutrino_base: float, thrust_by_drive: Dictionary) -> Vector3:
	var out := Vector3(em_base, neutrino_base, 0.0)
	for drive: DriveProfile in thrust_by_drive:
		var mn: float = thrust_by_drive[drive] / 1e6
		out += Vector3(drive.em_per_meganewton, drive.neutrino_per_meganewton,
				drive.gravimetric_per_meganewton) * mn
	return out


## The thrust each drive is giving now: DriveProfile to newtons, summed over the engines
## of [param ship] that push. Each engine (thruster, gravimetric drive) counts under its
## own drive, so a ship mixing chemical and gravimetric engines gives off both.
static func thrust_by_drive(ship: Node3D) -> Dictionary:
	var out := {}
	if not ship.has_node("Engines"):
		return out
	var engines: Node = ship.get_node("Engines")
	var all: Array = engines.thrusters.duplicate()
	if engines.gravimetric:
		all.append(engines.gravimetric)
	for engine in all:
		var newtons := (engine.force_vector as Vector3).length()
		if newtons > 0.0 and engine.drive:
			out[engine.drive] = out.get(engine.drive, 0.0) + newtons
	return out


## The thrust all of [param ship]'s engines are putting out now, in newtons (the sum of
## thrust_by_drive).
static func thrust_now(ship: Node3D) -> float:
	var total := 0.0
	for newtons: float in thrust_by_drive(ship).values():
		total += newtons
	return total


## How far [param ship] reaches from its origin, in metres: the radius of a
## sphere around everything it is made of, for visual detection. Its own
## collision shapes and those of physics bodies inside it (the Hyperion's hull
## is static bodies in its model), never areas (docks, launch bays). Read from
## the physics server, so it works with no renderer. -1 when it has no shapes
## yet.
static func reach(ship: PhysicsBody3D) -> float:
	var radius := 0.0
	var shapes := 0
	var to_ship := ship.global_transform.affine_inverse()
	var bodies: Array[Node] = [ship]
	bodies.append_array(ship.find_children("*", "PhysicsBody3D", true, false))
	for body: PhysicsBody3D in bodies:
		var rid := body.get_rid()
		var body_in_ship := to_ship * body.global_transform if body != ship else Transform3D()
		for i in PhysicsServer3D.body_get_shape_count(rid):
			shapes += 1
			radius = maxf(radius, _shape_reach(PhysicsServer3D.body_get_shape(rid, i),
					body_in_ship * PhysicsServer3D.body_get_shape_transform(rid, i)))
	return radius if shapes > 0 else -1.0


## Whether [param sensor] at [param from] picks up [param other] now. Each
## signature falls off with the square of the distance (in km: an output of
## 1.0 is a signal of 1.0 at 1 km). Higher sensitivity is better: sensitivity
## S picks up signals down to 1/S, so 0 is blind. It is also seen when it looks
## bigger than the sensor's visual acuity (degrees across), whatever it emits.
## [param medium] is the zone's space (null: clear): a range factor f per
## emission works like the distance divided by f, so the signal is times f
## squared, and past its fades_from_m f shrinks with the distance; past its
## visual limit nothing is seen by eye. Inside its tachyon
## halo (SpaceObject.tachyon_halo_m, a nav beacon) it is always picked up.
static func detects(sensor: Sensor, from: Vector3, other: SpaceObject,
		medium: SensorMedium = null) -> bool:
	if other.in_tachyon_halo(from):
		return true
	var distance_squared := from.distance_squared_to(other.global_position)
	var km_squared := distance_squared / 1e6
	var reach := Vector3.ONE
	if medium:
		reach = Vector3(medium.em_range, medium.neutrino_range, medium.gravimetric_range)
		if medium.fades_from_m > 0.0 and distance_squared > medium.fades_from_m * medium.fades_from_m:
			reach *= medium.fades_from_m / sqrt(distance_squared)
	var em_signal := other.em_output * reach.x * reach.x / km_squared
	var neutrino_signal := other.neutron_output * reach.y * reach.y / km_squared
	var gravimetric_signal := other.gravimetric_output * reach.z * reach.z / km_squared
	if em_signal * sensor.em_sensitive > 1.0 or neutrino_signal * sensor.neutrino_sensitive > 1.0 \
			or gravimetric_signal * sensor.gravametric_sensitive > 1.0:
		return true
	if sensor.visual_acuity_degrees > 0.0:
		if medium and medium.visual_limit_m > 0.0 \
				and distance_squared > medium.visual_limit_m * medium.visual_limit_m:
			return false
		var across := rad_to_deg(2.0 * atan2(other.visual_radius(), sqrt(distance_squared)))
		return across > sensor.visual_acuity_degrees
	return false


## How far [param shape], placed at [param at] in the body, reaches from the
## body's origin.
static func _shape_reach(shape: RID, at: Transform3D) -> float:
	var data: Variant = PhysicsServer3D.shape_get_data(shape)
	var stretch := at.basis.get_scale()
	var widest := maxf(absf(stretch.x), maxf(absf(stretch.y), absf(stretch.z)))
	match PhysicsServer3D.shape_get_type(shape):
		PhysicsServer3D.SHAPE_SPHERE:
			return at.origin.length() + float(data) * widest
		PhysicsServer3D.SHAPE_BOX:
			return at.origin.length() + (data as Vector3).length() * widest
		PhysicsServer3D.SHAPE_CAPSULE, PhysicsServer3D.SHAPE_CYLINDER:
			var d: Dictionary = data
			return at.origin.length() + Vector2(d["radius"], d["height"] / 2.0).length() * widest
		PhysicsServer3D.SHAPE_CONVEX_POLYGON:
			return _points_reach(data, at)
		PhysicsServer3D.SHAPE_CONCAVE_POLYGON:
			return _points_reach((data as Dictionary)["faces"], at)
	return 0.0


static func _points_reach(points: PackedVector3Array, at: Transform3D) -> float:
	var furthest := 0.0
	for p in points:
		furthest = maxf(furthest, (at * p).length())
	return furthest
