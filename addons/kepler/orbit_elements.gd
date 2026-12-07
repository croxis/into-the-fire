@tool
class_name OrbitElements
extends Resource
## The six Keplerian elements of one orbit, as an author writes them:
## astronomers' convention (ecliptic, Z up), angles in degrees. The mean
## anomaly is at the system's epoch (time 0). [Kepler] turns them into a state.

## Semi-major axis, in [member distance_unit]: AU round a star, km round a
## planet (or round a very small star).
@export var semi_major_axis := 1.0
@export var distance_unit := Kepler.DistanceUnit.AU
## 0 is a circle; must stay below 1 (no escape orbits on rails).
@export_range(0.0, 0.999, 0.0001) var eccentricity := 0.0
@export_range(0.0, 180.0, 0.001, "degrees") var inclination_deg := 0.0
## Longitude of the ascending node, Ω.
@export_range(0.0, 360.0, 0.001, "degrees") var ascending_node_deg := 0.0
## Argument of periapsis, ω.
@export_range(0.0, 360.0, 0.001, "degrees") var argument_of_periapsis_deg := 0.0
## Mean anomaly at the epoch, M0. Bodies sharing an orbit differ only here
## (a trailing L5 point is the leader's M0 − 60).
@export_range(-360.0, 360.0, 0.001, "degrees") var mean_anomaly_deg := 0.0


func semi_major_axis_m() -> float:
	return Kepler.metres(semi_major_axis, distance_unit)
