extends Resource
class_name SensorMedium
## What a zone's space does to sensors (fog of war), channel by channel. A
## zone with none (System.sensor_medium null) is clear space. Hyperspace
## (owner, 2026-12-05): emission ranges halved, nothing seen by eye past 3 km,
## where its visual fog hides ships. A future tachyon channel (beacons) keeps
## its full range there.

## How far each emission carries here, as a share of its clear-space range:
## 0.5 works like being twice as far away (a quarter of the signal).
@export var em_range := 1.0
@export var neutrino_range := 1.0
@export var gravimetric_range := 1.0
## Past this many metres emissions fall off with the fourth power of the distance, not the
## square: what would carry to r carries to sqrt(r x this). 0: they don't. Hyperspace: 15 km
## (owner, 2026-12-28), so a capital ship's engines aren't seen from the next beacon, and
## small craft, none of them seen from further, are found as before (raids are tuned on it).
@export var fades_from_m := 0.0
## Nothing is seen by eye further than this, in metres, however big it looks.
## 0: no limit.
@export var visual_limit_m := 0.0
