class_name LostInHyperspace
extends RefCounted
## Server: a ship that detects no nav beacon and no other ship in hyperspace is lost
## (owner, 2026-12-28). After System.lost_after_seconds it is destroyed, with its cargo;
## its crew respawn as for any lost ship. Detecting either ends the countdown, and
## the next one starts afresh. Each Ship owns one (Ship.lost).
##
## By the ship's own sensors, not its side's picture: a beacon is detected in its halo, on
## a beam to it, or in the halo of one joined to it (Ship.can_sense). Checked right after
## the zone's sensor sweep, twice a second, so a ship that just arrived is not lost for
## want of a first look. Counted in ticks, so a paused world doesn't count on. Not saved:
## a world loaded again starts the countdown again.

const NOT_LOST := -1

## The server tick it is destroyed at, or NOT_LOST. Players aboard are sent it (LostLabel).
var deadline := NOT_LOST

var _ship: Ship


func _init(ship: Ship) -> void:
	_ship = ship


func is_lost() -> bool:
	return deadline != NOT_LOST


## Whole seconds left at server tick [param now].
func seconds_left(now: float) -> int:
	return WorldStatus.seconds_until(deadline, now)


## Server: after a sweep of its zone, where ships are destroyed
## [param after_seconds] after losing their bearings.
func update(after_seconds: float) -> void:
	if _ship.is_station or _ship.never_lost or _ship.rides.is_on() or _has_bearings():
		if is_lost():
			_set_deadline(NOT_LOST)
			Log.log([_ship.name, " has its bearings again"], Log.MessageType.INFO)
		return
	if not is_lost():
		Log.log([_ship.name, " is lost in hyperspace: no beacon or ship in range"], Log.MessageType.INFO)
		_set_deadline(NetworkTime.tick + roundi(after_seconds * NetworkTime.tickrate))
	elif NetworkTime.tick >= deadline:
		_ship.leaves_cargo = false
		_ship.destroy("it was lost in hyperspace")
	else:
		_set_deadline(deadline)  # Again, for a player who came aboard or back meanwhile.


func _has_bearings() -> bool:
	for seen in _ship.detected_ships:  # Untyped: one may have been freed.
		if is_instance_valid(seen) and not seen.is_queued_for_deletion() \
				and (seen is Ship or (seen as SpaceObject).tachyon_halo_m > 0.0):
			return true
	return false


func _set_deadline(tick: int) -> void:
	deadline = tick
	_ship.tell_players(_ship._receive_lost, tick)
