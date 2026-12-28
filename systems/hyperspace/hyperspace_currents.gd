class_name HyperspaceCurrents
extends RefCounted
## How hyperspace itself moves (owner's design, 2026-12-05; hyperspace slice 2
## step 4): the current at a place and time, m/s. Each System with
## [member System.currents_rms] has one (System.current_at); Ship.forces.medium
## carries ships along.
##
## A pure function of place, time and the world's seed, with no state: the
## server and the pilot's client work out the same push for the same tick, live
## or replayed, so nothing is sent but the seed (WorldReplicator).
##
## It is a sum of WAVES sine waves, each running across its own way of travel
## (like a swell that moves you sideways): smooth, never repeating in practice,
## and water-like, with no places where ships would gather.

const WAVES := 8
## Each wave's length, metres. Shorter ones average out under a ship at 1.5 km/s.
const SHORTEST := 60000.0
const LONGEST := 120000.0
## How long each takes to pass a place, seconds.
const QUICKEST := 600.0
const SLOWEST := 1200.0
## No current within CALM_WITHIN of a nav beacon, its halo (owner, 2026-12-28; was 15 km),
## all of it from FULL_FROM on. A client works the calm out from the beacons it has been told
## of. Past the halo it has one it left (System._beacons) and one it comes to along the beam;
## coming in off the beam to one it never saw, its prediction is a little out, some cm a tick at
## most, until it is in the halo.
const CALM_WITHIN := 30000.0
const FULL_FROM := 40000.0

var world_seed: int

var _along := PackedVector3Array()  # Wave vectors, radians a metre.
var _push := PackedVector3Array()  # Each wave's largest push, m/s.
var _turning := PackedFloat64Array()  # Radians a second.
var _phase := PackedFloat64Array()


## [param rms] is their usual speed, m/s.
func _init(seed_of_world: int, rms: float) -> void:
	world_seed = seed_of_world
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of_world
	for i in WAVES:
		var way := _direction(rng)
		var across := way.cross(_direction(rng)).normalized()
		_along.append(way * TAU / rng.randf_range(SHORTEST, LONGEST))
		_push.append(across * rms * sqrt(2.0 / WAVES))
		_turning.append(TAU / rng.randf_range(QUICKEST, SLOWEST))
		_phase.append(rng.randf() * TAU)


## The current at [param place] at [param seconds] (System.seconds_at), far
## from any beacon.
func at(place: Vector3, seconds: float) -> Vector3:
	var out := Vector3.ZERO
	for i in WAVES:
		out += _push[i] * sin(_along[i].dot(place) + _turning[i] * seconds + _phase[i])
	return out


## How much of the current is left [param distance] from a beacon, 0 to 1.
static func share_at(distance: float) -> float:
	return smoothstep(CALM_WITHIN, FULL_FROM, distance)


static func _direction(rng: RandomNumberGenerator) -> Vector3:
	var z := rng.randf_range(-1.0, 1.0)
	var turn := rng.randf() * TAU
	var r := sqrt(1.0 - z * z)
	return Vector3(r * cos(turn), r * sin(turn), z)
