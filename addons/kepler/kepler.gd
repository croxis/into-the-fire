class_name Kepler
extends RefCounted
## Keplerian orbit maths: pure functions, no nodes and no state.
##
## Orbital elements use the astronomers' convention (ecliptic, Z up, angles in
## degrees); results come out in Godot's frame (Y up), in metres, seconds and
## metres per second. Elliptical orbits only (eccentricity below 1).
##
## A body's orbit uses only its parent's G·M (the body's own mass is ignored),
## so bodies sharing an orbit share its period: a Lagrange point is just the
## same elements with the mean anomaly shifted by 60°.
##
## Constants are the IAU 2015 nominal values. G·M is known far better than G or
## M alone, so masses given in solar, Earth or Jupiter masses never go through G.

enum DistanceUnit { METRES, KILOMETRES, AU }
enum MassUnit { KILOGRAMS, SOLAR, EARTH, JUPITER }

const AU := 149_597_870_700.0  ## Metres (IAU 2012, exact).
const GM_SUN := 1.3271244e20  ## m³/s².
const GM_EARTH := 3.986004e14  ## m³/s².
const GM_JUPITER := 1.2668653e17  ## m³/s².
const G := 6.6743e-11  ## m³/(kg·s²), for masses given in kilograms.

const _MAX_ITERATIONS := 30
const _TOLERANCE := 1e-14


## Where a body is and how it moves, relative to its parent (or to the system,
## when an [Ephemeris] returns it).
class State:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO


static func metres(value: float, unit: DistanceUnit) -> float:
	match unit:
		DistanceUnit.KILOMETRES:
			return value * 1000.0
		DistanceUnit.AU:
			return value * AU
	return value


## G·M in m³/s² for a mass in [param unit].
static func gm(mass: float, unit: MassUnit) -> float:
	match unit:
		MassUnit.SOLAR:
			return mass * GM_SUN
		MassUnit.EARTH:
			return mass * GM_EARTH
		MassUnit.JUPITER:
			return mass * GM_JUPITER
	return mass * G


## Radians per second, for an orbit of semi-major axis [param a] metres round a
## parent of G·M [param mu].
static func mean_motion(mu: float, a: float) -> float:
	return sqrt(mu / (a * a * a))


## Seconds (Kepler's third law).
static func period(mu: float, a: float) -> float:
	return TAU / mean_motion(mu, a)


## Radius of a body's sphere of influence, a·(m/M)^(2/5), in metres.
static func soi_radius(a: float, mu_body: float, mu_parent: float) -> float:
	return a * pow(mu_body / mu_parent, 0.4)


## Solves Kepler's equation E − e·sin E = M for the eccentric anomaly E
## (radians), by Newton's method. [param mean_anomaly] is in radians.
static func eccentric_anomaly(mean_anomaly: float, e: float) -> float:
	var m := wrapf(mean_anomaly, -PI, PI)
	# Starting guess good for every e < 1 (Danby): M + 0.85·e·sign(sin M).
	var big_e := m + 0.85 * e * signf(sin(m))
	for i in _MAX_ITERATIONS:
		var step := (big_e - e * sin(big_e) - m) / (1.0 - e * cos(big_e))
		big_e -= step
		if absf(step) < _TOLERANCE:
			break
	# Back to the caller's turn, so E - e·sin E equals the M it gave.
	return big_e + (mean_anomaly - m)


## Position and velocity at [param t] seconds after the elements' epoch,
## relative to the parent, in Godot's frame.
static func state_at(elements: OrbitElements, mu: float, t: float) -> State:
	var a := elements.semi_major_axis_m()
	var e := elements.eccentricity
	var n := mean_motion(mu, a)
	var mean := fposmod(deg_to_rad(elements.mean_anomaly_deg) + n * t, TAU)
	var big_e := eccentric_anomaly(mean, e)
	var cos_e := cos(big_e)
	var sin_e := sin(big_e)
	var root := sqrt(1.0 - e * e)
	var k := 1.0 - e * cos_e
	# In the orbit's own plane: x towards periapsis, y 90° ahead.
	var x := a * (cos_e - e)
	var y := a * root * sin_e
	var vx := -n * a * sin_e / k
	var vy := n * a * root * cos_e / k
	var axes := _perifocal_axes(elements)
	var s := State.new()
	s.position = ecliptic_to_godot(axes[0] * x + axes[1] * y)
	s.velocity = ecliptic_to_godot(axes[0] * vx + axes[1] * vy)
	return s


## Ecliptic (Z up, X to the vernal equinox) to Godot (Y up): (x, z, −y). A
## rotation, so prograde orbits turn anticlockwise seen from +Y.
static func ecliptic_to_godot(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y)


## The unit vectors P (to periapsis) and Q (90° ahead), in the ecliptic frame.
static func _perifocal_axes(elements: OrbitElements) -> Array[Vector3]:
	var node := deg_to_rad(elements.ascending_node_deg)
	var peri := deg_to_rad(elements.argument_of_periapsis_deg)
	var inc := deg_to_rad(elements.inclination_deg)
	var cn := cos(node)
	var sn := sin(node)
	var cw := cos(peri)
	var sw := sin(peri)
	var ci := cos(inc)
	var si := sin(inc)
	var p := Vector3(cw * cn - sw * ci * sn, cw * sn + sw * ci * cn, sw * si)
	var q := Vector3(-sw * cn - cw * ci * sn, -sw * sn + cw * ci * cn, cw * si)
	return [p, q]
