class_name StarPlaces
extends RefCounted
## Where stars are in hyperspace (owner, 2026-12-05, 2026-12-13): their places in
## the star catalogue (Sol at the origin, light years) times a scale, metres of
## hyperspace per light year (Scenario.hyperspace_m_per_ly). Server only: clients
## learn places from the nav beacons they detect.

const LY_PER_PARSEC := 3.261563777


## The place of the star with proper name [param star] at [param m_per_ly], or
## System.NO_HYPERSPACE_POINT (no star, no scale, or not in the catalogue). Waits
## for the catalogue if it is still loading.
static func point_for(star: String, m_per_ly: float) -> Vector3:
	if star.is_empty() or m_per_ly <= 0.0:
		return System.NO_HYPERSPACE_POINT
	var parsecs: Variant = StarCatalogs.require().get_star_position(star)
	if parsecs == null:
		Log.log(["Star ", star, " is not in the catalogue: its system has no place in hyperspace"],
				Log.MessageType.WARNING)
		return System.NO_HYPERSPACE_POINT
	return (parsecs as Vector3) * LY_PER_PARSEC * m_per_ly
