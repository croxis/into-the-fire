extends Resource
class_name Sensor

@export var name := ""
## Higher is better: a sensitivity of S picks up signals down to 1/S. A ship's
## output of 1.0 is a signal of 1.0 at 1 km, falling off with the square of the
## distance, so sensitivity 1 sees it within 1 km and 100 within 10 km. 0 is blind.
@export var em_sensitive := 1.0
@export var neutrino_sensitive := 1.0
@export var gravametric_sensitive := 1.0
## Tachyons: the beams between nav beacons in hyperspace (TachyonBeams), as
## sensitive as the others; no zone dulls them. 0: no tachyon channel.
@export var tachyon_sensitive := 1.0
## The leak of a hacked transponder (Transponder), as sensitive as the others:
## 0.25 picks it up within 500 m, which blows its cover. 0: takes any broadcast
## ID at its word, as stations do (owner, 2026-12-22).
@export var leak_sensitive := 0.0
## Visual: a ship is seen when it looks wider than this many degrees (2 x
## atan(radius / distance)). At 1, a 50 m ship is seen within about 5.7 km.
## 0: no visual sensor.
@export var visual_acuity_degrees := 1.0
