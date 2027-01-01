class_name BeamSlide
extends StationKeeping
## Goes to a place and keeps station there (StationKeeping), but beside the
## tachyon beams on the way (AiPilot.keep_station_by_beams), far enough off for others not to come
## upon it. The way is HyperspaceNav's.
##
## On the way its nose is along the leg it flies, not toward each correction: a current can swing
## harder than a Raider carrier's reverse jets push, and across the beam it then has its side jets, three times as
## strong, to stay by it. Once near its place it turns no more: others dock with it.

## It cuts a corner by no more than this, m.
const CUT := 2000.0
## This near its place it turns no more, m.
const NEAR := 2000.0
## It plans its speed with this share of what its jets can do: the rest is for the currents. With all
## of it, one came into a turn too fast and to within 15.4 km of the beacon, where its gate opens at 15.
const PLANNED := 0.5

var _aside: float  # How far off the beams it goes, m.
var _clear: float  # And from the beacons it passes.
var _way := PackedVector3Array()  # Still to fly to; the last is the place itself.
var _from := Vector3.INF  # Where the leg it is on began.


func _init(place: Vector3, aside: float, clear: float) -> void:
	super(place)
	_aside = aside
	_clear = clear


func steer(ship: Ship) -> Array[Vector3]:
	var at := ship.global_position
	var a := Steering.accelerations(ship)
	var push := minf(a.reverse, minf(a.lateral, a.vertical)) * Steering.BRAKE_MARGIN
	if not _from.is_finite():
		_from = at
		_way = HyperspaceNav.way_beside(System.find_for(ship), at, target(), _aside, _clear)
	var moving := ship.linear_velocity - ship.reference_velocity()
	while _way.size() > 1 and _is_at_corner(at, moving.length(), push):
		_from = _way[0]
		_way.remove_at(0)
	var along := _from.direction_to(_way[0])
	var turn := Steering.turn_toward(ship, ship.global_basis.orthonormalized().transposed(), Vector3.ZERO, along)
	if _way.size() == 1:
		# Aims at the place itself: a swing of the current can be more than its jets brake with, and
		# carry it past.
		var kept := super(ship)
		if at.distance_to(target()) > NEAR:
			kept[1] = turn
		return kept
	# Along the leg, and back to it when a current pushes it off.
	var off := _from + along * (at - _from).dot(along) - at
	var back := off.normalized() * minf(sqrt(2.0 * push * off.length()), off.length() * RATE)
	var wanted := along * _speed(at, push * PLANNED) + back + ship.reference_velocity()
	var to_local := ship.global_basis.orthonormalized().transposed()
	return [Steering.throttle_toward(to_local * (wanted - ship.linear_velocity), a, RESPONSE), turn]


## How fast it may go now to take every corner still to come, and to stop at the end.
func _speed(at: Vector3, push: float) -> float:
	var fastest := INF
	var far := 0.0
	var before := at
	for i in _way.size():
		far += before.distance_to(_way[i])
		before = _way[i]
		var there := 0.0 if i == _way.size() - 1 else _corner_speed(i, push)
		fastest = minf(fastest, sqrt(there * there + 2.0 * push * far))
	return fastest


func _corner_speed(i: int, push: float) -> float:
	return HyperspaceNav.corner_speed(_angle(i), push, _room(i))


func _is_at_corner(at: Vector3, speed: float, push: float) -> bool:
	var begins := minf(_room(0), HyperspaceNav.turn_distance(speed, _angle(0), push))
	return (_way[0] - at).dot(_from.direction_to(_way[0])) <= maxf(begins, 1.0)


## How sharply it turns at the place [param i] of its way.
func _angle(i: int) -> float:
	var before := _from if i == 0 else _way[i - 1]
	return before.direction_to(_way[i]).angle_to(_way[i].direction_to(_way[i + 1]))


## How far before that place the turn may begin, m: never past the middle of a leg.
func _room(i: int) -> float:
	var before := _from if i == 0 else _way[i - 1]
	return maxf(minf(CUT, minf(before.distance_to(_way[i]), _way[i].distance_to(_way[i + 1])) / 2.0), 1.0)
