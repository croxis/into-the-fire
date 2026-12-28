class_name NavBeacons
extends RefCounted
## Nav beacons in hyperspace (owner, 2026-12-12; the first piece of hyperspace
## slice 2). A gate isn't in hyperspace itself; its system's point there
## (System.hyperspace_point) has a beacon, `b5:nav_beacon`: a SpaceObject with
## nothing to see or hit, named for its system ("Sol Beacon"). Sensors find it
## by its tachyon halo (SpaceObject.tachyon_halo_m, 30 km), whatever hyperspace
## does to sensors; fog of war then shows it on the HUD and lets it be
## targeted like a station. Beacons are joined by tachyon beams (TachyonBeams):
## a ship that picks one up detects the beacons at its ends, and one in a
## beacon's halo those joined to it.

const SCENE_ID := &"b5:nav_beacon"


## Server: puts a beacon at the point of every system in [param galaxy] that has
## one, in its hyperspace zone (none without one), and joins them by beams.
## Once, as the world is built.
static func place_all(galaxy: Galaxy) -> void:
	var hyperspace := galaxy.zones.hyperspace()
	if hyperspace == null:
		return
	var placed: Array[SpaceObject] = []
	for system in galaxy.zones.systems():
		if system == hyperspace or not system.has_hyperspace_point():
			continue
		var beacon := Content.instantiate(SCENE_ID) as SpaceObject
		if beacon == null:
			push_error("No %s to mark %s in hyperspace" % [SCENE_ID, system.title()])
			continue
		beacon.name = "%s Beacon" % system.title()
		beacon.kept_in_saves = false  # Made again from the systems as a world is built.
		beacon.transform = Transform3D(Basis(), system.hyperspace_point)
		var route := beacon.get_component(BeaconRoute) as BeaconRoute
		if route:
			route.system = system  # Its gate opens for ships arriving (auto-open).
		hyperspace.add_object(beacon)
		placed.append(beacon)
	hyperspace.beams.connect_nearest(placed)
	for beacon in placed:
		var route := beacon.get_component(BeaconRoute) as BeaconRoute
		var nearest := Vector3.ZERO
		for other in placed:
			var way := other.global_position - beacon.global_position
			if other != beacon and (nearest == Vector3.ZERO or way.length() < nearest.length()):
				nearest = way
		if route:
			route.system.hyperspace_ahead = nearest.normalized()
