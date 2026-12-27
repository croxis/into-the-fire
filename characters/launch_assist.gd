class_name LaunchAssist
extends RefCounted
## The player's "Flight Assist After Launch" setting (owner, 2026-12-27; on by default):
## a player who launches gets autospin at once and autobreak once clear of the bay, as
## if they had pressed the two switches themselves. New pilots otherwise coast off
## spinning, not knowing the switches are there.
##
## The setting is the client's, the helm runs on the server and in our prediction. So
## it is never sent: the player's own machine adds the presses to its input record
## (Character._apply_input), which both apply on the same tick, as for a real press.
##
## Autobreak waits until the ship is CLEAR of where it left the carrier: at once, it
## would stop the ship in the launch lane, in the way of the arms and the next launch.
## A switch the pilot presses first is theirs, and is left alone.
##
## Made only for a launch (Character.tell_launched, from ShipLaunch): not
## for a jump, a respawn or taking a helm, and never for an NPC.

const SECTION := "gameplay"
const KEY := "flight_assist_after_launch"
## How far from its carrier's bay a ship is clear, in metres (as CargoRun.LEFT_BAY).
const CLEAR := 150.0

var _carrier_id: int
## How far the ship has moved from its bay, its carrier's own motion left out. Summed
## from velocities: a client draws the carrier in the past, 230 m behind on rails.
var _moved := Vector3.ZERO
var _spin_settled := false
var _break_settled := false


## Whether this machine's player wants it.
static func wanted() -> bool:
	return PlayerConfig.get_config(SECTION, KEY, true) == true


static func set_wanted(on: bool) -> void:
	PlayerConfig.set_config(SECTION, KEY, on)


func _init(carrier_id: int) -> void:
	_carrier_id = carrier_id


## Both switches have been seen to: nothing more to do.
func is_done() -> bool:
	return _spin_settled and _break_settled


## This tick's [autospin, autobreak] presses for [param helm] of [param ship]: the
## pilot's own ([param spin_pressed], [param break_pressed]) and those it adds.
func presses(helm: HelmCapability, ship: Ship, dt: float, spin_pressed: bool, break_pressed: bool) -> Array[bool]:
	if not wanted():
		_spin_settled = true
		_break_settled = true
	if not _spin_settled:
		_spin_settled = true
		spin_pressed = spin_pressed or not helm.autospin
	if break_pressed:
		_break_settled = true
	elif not _break_settled and not ship.freeze:  # Frozen: still on its launch arm.
		_moved += (ship.linear_velocity - _carrier_velocity(ship)) * dt
		if _moved.length() > CLEAR and helm.autobreak_works():
			_break_settled = true
			break_pressed = not helm.autobreak
			Log.log(["Flight assist: autobreak for ", ship.name, " ", roundi(_moved.length()), " m from its bay"],
					Log.MessageType.INFO)
	return [spin_pressed, break_pressed]


func _carrier_velocity(ship: Ship) -> Vector3:
	var system := System.find_for(ship)
	for other in system.get_ships() if system else ([] as Array[Ship]):
		if other.ship_id == _carrier_id and not other.is_queued_for_deletion():
			# A client draws other ships from snapshots, where the body's own velocity reads zero.
			# One on rails it moves by the ephemeris instead, and its snapshots say nothing.
			return other.motion_velocity() if other.on_rails() else other.snapshots.velocity()
	return ship.reference_velocity()  # Gone, or not known here.
