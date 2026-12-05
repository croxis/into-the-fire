class_name HyperspaceFlashes
extends RefCounted
## When hyperspace's lightning flashes, for a style to draw (classic B5, from
## the owner's reference video, 2026-12-05): the whole medium lights up at once
## and fades in about half a second; flashes come 0.6-1.4 s apart, about half of
## them strong and the rest a third as bright; a strong one is often followed
## by a dark spell. Cosmetic and per client: each machine has its own random
## flashes, nothing is sent.
##
## [member reduced] is the player's "reduce flashes" setting (owner,
## 2026-12-05): flashes are dimmer and rise gently, and the dark spells are
## shallower, so there is no sudden large change of brightness.
##
## Call [method advance] once a frame, then read [member flash] (0 none, about
## 1 at a strong peak), [member dim] (1 normal, lower in a dark spell) and
## [member direction] (where the latest flash came from, a unit vector).

## Seconds between flashes. The minimum keeps them under 3 a second, the
## common photosensitivity limit, even before [member reduced].
var min_gap := 0.6
var max_gap := 1.4
## Chance a flash is strong; the rest are weak.
var strong_chance := 0.5
## A weak flash's peak, as a share of a strong one's.
var weak_peak := 0.35
## Seconds for a flash to fade to about a third (exponential).
var fade_seconds := 0.2
## Chance a strong flash is followed by a dark spell, its brightness, length
## (seconds) and how long after the flash it starts.
var dip_chance := 0.6
var dip_depth := 0.3
var min_dip := 0.4
var max_dip := 1.0
var dip_delay := 0.4
## Seconds for brightness to move into or out of a dark spell.
var dip_ease := 0.3

## Reduced: peaks this much lower, rising over [member reduced_rise] seconds,
## dark spells this deep.
var reduced_peak := 0.3
var reduced_rise := 0.3
var reduced_dip_depth := 0.7

var reduced := false
var flash := 0.0
var dim := 1.0
var direction := Vector3.UP

var _rng := RandomNumberGenerator.new()
var _to_next := 0.0
var _rising := 0.0  # Brightness still to add (reduced: flashes rise gently).
var _to_dip := -1.0  # Seconds until a dark spell starts (< 0: none coming).
var _dip_left := 0.0


## [param seed] 0: a random one. Tests pass their own.
func _init(seed := 0) -> void:
	if seed != 0:
		_rng.seed = seed
	else:
		_rng.randomize()
	_to_next = _rng.randf_range(min_gap, max_gap)


## Moves on [param delta] seconds.
func advance(delta: float) -> void:
	flash *= exp(-delta / fade_seconds)
	if _rising > 0.0:
		var step := minf(_rising, delta * _peak_scale() / reduced_rise)
		flash += step
		_rising -= step
	_to_next -= delta
	if _to_next <= 0.0:
		_strike()
		_to_next += _rng.randf_range(min_gap, max_gap)
	_advance_dip(delta)


func _strike() -> void:
	var strong := _rng.randf() < strong_chance
	var peak := (_rng.randf_range(0.8, 1.0) if strong else weak_peak * _rng.randf_range(0.6, 1.0)) * _peak_scale()
	if reduced:
		_rising = maxf(_rising, peak - flash)
	else:
		flash = maxf(flash, peak)
	direction = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	direction = direction.normalized() if direction.length() > 0.01 else Vector3.UP
	# A new flash ends a dark spell; a strong one may start the next.
	_dip_left = 0.0
	_to_dip = dip_delay if strong and _rng.randf() < dip_chance else -1.0


func _advance_dip(delta: float) -> void:
	if _to_dip >= 0.0:
		_to_dip -= delta
		if _to_dip < 0.0:
			_dip_left = _rng.randf_range(min_dip, max_dip)
	var target := 1.0
	if _dip_left > 0.0:
		_dip_left -= delta
		target = reduced_dip_depth if reduced else dip_depth
	dim = move_toward(dim, target, delta / dip_ease)


func _peak_scale() -> float:
	return reduced_peak if reduced else 1.0
