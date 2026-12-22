class_name HuntSearch
extends RefCounted
## Where a pilot looks for a hostile, relative to the system's jump gate
## (ThreatMemory): first where it was last seen, then points RADIUS round about,
## so its own sensors (a Starfury sees an idle ship from about 10 km) cover the
## space it may have drifted into. HuntSystem flies it.

## How far round the last known place it looks, m.
const RADIUS := 10000.0
## Within this of a point, it has looked there, m.
const REACHED := 1000.0
## So near for LOOK_SECONDS, it has looked there too, m: a station's hull may keep it off.
const NEAR := 5000.0
const LOOK_SECONDS := 30.0


## The points to fly to in turn for a hostile last seen at [param local].
static func legs(local: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = [local]
	for way: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.LEFT, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
		out.append(local + way * RADIUS)
	return out


## Which of [param threats] (ThreatMemory.threats_in) a pilot at [param from]
## looks for: the last seen; of those seen just now, the nearest. 0 for none.
static func pick(threats: Dictionary, from: Vector3) -> int:
	var best := 0
	for id: int in threats:
		if best == 0 or threats[id]["seen"] > threats[best]["seen"] or (threats[id]["seen"] == threats[best]["seen"] \
				and from.distance_to(threats[id]["local"]) < from.distance_to(threats[best]["local"])):
			best = id
	return best
