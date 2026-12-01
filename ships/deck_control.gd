class_name DeckControl
extends RefCounted
## Server: a carrier's launch and recovery traffic (deck control slice 1, owner
## 2026-11-30). One per ship (Ship.deck), made when first used.
##
## Lanes are the carrier's docking bays (DockingPolicy.bays_of): one ship at a
## time each (B5's main bay, each of the Hyperion's three bays, which launch too).
## A lane is free when nobody is cleared for it, nothing is inside it, and its
## cooldown is over: COOLDOWN_TICKS from when the last ship left its area
## (owner: the cooldown starts after the ship leaves the bay's collision area).
##
## Docking needs a clearance (request_dock): a free lane is reserved for that
## ship, or it waits in a queue, first come first served, granted as lanes free
## up (update, a few times a second). A clearance lapses after CLEARANCE_TICKS,
## or when its ship is gone or docked. Launches use a lane only when it is free
## (may_launch_from); a launch that finds no free bay waits in its own queue and
## goes when one is (queue_launch). Waiting ships come first: they are in space.
##
## Deck control runs itself for now; a DeckControl console (slice 2) lets
## whoever sits there reorder or refuse.

## How long a bay stays shut after a ship leaves it (3 s; placeholder).
const COOLDOWN_TICKS := 180
## How long a clearance holds its lane for a ship flying in (2 min; placeholder).
const CLEARANCE_TICKS := 7200


class Lane:
	var area: Area3D
	var cleared: WeakRef = null  # The Ship cleared to dock here, if any.
	var cleared_until := 0
	var busy := false  # Something was inside at the last update.
	var cool_until := 0

	func cleared_ship() -> Ship:
		var s: Ship = cleared.get_ref() if cleared else null
		return s if s and s.is_inside_tree() and not s.is_queued_for_deletion() else null


var _carrier: Ship
var _lanes: Array[Lane] = []
var _found := false
var _now := 0
var _dock_queue: Array[WeakRef] = []  # Ships waiting for a lane, in order.
var _launch_queue: Array[WeakRef] = []  # Characters waiting to launch, in order.


func _init(carrier: Ship) -> void:
	_carrier = carrier


## The lanes' areas, in scene order.
func lanes() -> Array[Area3D]:
	var out: Array[Area3D] = []
	for lane in _all():
		out.append(lane.area)
	return out


## The lane [param ship] is cleared for, or null.
func cleared_lane(ship: Ship) -> Area3D:
	for lane in _all():
		if lane.cleared_ship() == ship:
			return lane.area
	return null


## Where [param ship] stands in the docking queue: 1 next, 0 not waiting.
func place_in_queue(ship: Ship) -> int:
	_prune(_dock_queue)
	for i in _dock_queue.size():
		if _dock_queue[i].get_ref() == ship:
			return i + 1
	return 0


## [param ship] asks to dock: the lane it is cleared for (now or before; asking
## again renews it), else null and it waits in the queue. A free lane goes to
## the first in the queue, so a newcomer never jumps it; of free lanes, the
## nearest.
func request_dock(ship: Ship) -> Area3D:
	var held := _lane_of(ship)
	if held:
		held.cleared_until = _now + CLEARANCE_TICKS
		return held.area
	if place_in_queue(ship) == 0:
		_dock_queue.append(weakref(ship))
	_grant_docking()
	return cleared_lane(ship)


## Interim, until players ask by comms (slice 3): [param ship], already inside
## lane [param area] without a clearance, gets it if nobody else holds it,
## nobody waits, its cooldown is over and nothing else is inside. True when
## cleared.
func clear_on_entry(ship: Ship, area: Area3D) -> bool:
	var lane: Lane = null
	for l in _all():
		if l.area == area:
			lane = l
	_prune(_dock_queue)
	if lane == null or lane.cleared_ship() or not _dock_queue.is_empty() or _now < lane.cool_until:
		return false
	for body in area.get_overlapping_bodies():
		if body != ship and not _own(body):
			return false
	lane.cleared = weakref(ship)
	lane.cleared_until = _now + CLEARANCE_TICKS
	Log.log([ship.name, " cleared to dock on ", _carrier.name, " at ", area.name, " on entering"],
			Log.MessageType.INFO)
	return true


## [param ship] no longer wants to dock here (its order changed): its
## clearance or place in the queue goes to the next.
func release(ship: Ship) -> void:
	var lane := _lane_of(ship)
	if lane:
		lane.cleared = null
		Log.log([ship.name, " gives up its clearance for ", lane.area.name, " on ", _carrier.name],
				Log.MessageType.INFO)
	for i in range(_dock_queue.size() - 1, -1, -1):
		if _dock_queue[i].get_ref() == ship:
			_dock_queue.remove_at(i)


## A ship was just launched from lane [param area] (the Hyperion's spawner):
## the bay counts as busy at once, so the next launch can't take it before
## physics sees the ship, and its cooldown starts once the ship is clear.
func mark_used(area: Area3D) -> void:
	for lane in _all():
		if lane.area == area:
			lane.busy = true


## Whether a launch may use [param area] now: a lane only when it is free; a
## launch bay that is no lane (a B5 cobra arm), always.
func may_launch_from(area: Node) -> bool:
	for lane in _all():
		if lane.area == area:
			return _free(lane)
	return true


## [param character] waits for a free launch bay; launched by update. True when
## added (false when already waiting).
func queue_launch(character: Character) -> bool:
	_prune(_launch_queue)
	for w in _launch_queue:
		if w.get_ref() == character:
			return false
	_launch_queue.append(weakref(character))
	Log.log([character.name, " waits for a launch bay on ", _carrier.name, " (", _launch_queue.size(),
			" waiting)"], Log.MessageType.INFO)
	return true


## How many wait to launch.
func launches_waiting() -> int:
	_prune(_launch_queue)
	return _launch_queue.size()


## Server, a few times a second (Ship._rollback_tick): notes who is inside each
## lane and starts cooldowns, lets lapsed clearances go, grants waiting ships
## their lanes, then launches who waits while a bay is free.
func update(tick: int) -> void:
	_now = tick
	for lane in _all():
		var occupied := _occupied(lane.area)
		if lane.busy and not occupied:
			lane.cool_until = tick + COOLDOWN_TICKS
		lane.busy = occupied
		# A clearance lapses, unless its ship is in the bay by then (slowing to dock).
		var inside := lane.cleared_ship() != null and lane.area.overlaps_body(lane.cleared_ship())
		if lane.cleared and (lane.cleared_ship() == null or (tick > lane.cleared_until and not inside)):
			var s: Ship = lane.cleared.get_ref()
			if s and tick > lane.cleared_until and not s.is_queued_for_deletion():
				Log.log([s.name, "'s clearance for ", lane.area.name, " on ", _carrier.name, " lapsed"],
						Log.MessageType.INFO)
			lane.cleared = null
	_grant_docking()
	_launch_waiting()


func _grant_docking() -> void:
	_prune(_dock_queue)
	while not _dock_queue.is_empty():
		var ship: Ship = _dock_queue[0].get_ref()
		var lane := _free_lane_for(ship)
		if lane == null:
			return
		_dock_queue.pop_front()
		lane.cleared = weakref(ship)
		lane.cleared_until = _now + CLEARANCE_TICKS
		Log.log([ship.name, " cleared to dock on ", _carrier.name, " at ", lane.area.name], Log.MessageType.INFO)


func _free_lane_for(ship: Ship) -> Lane:
	var best: Lane = null
	for lane in _all():
		if not _free(lane):
			continue
		if best == null or _closer(ship, lane, best):
			best = lane
	return best


func _closer(ship: Ship, a: Lane, b: Lane) -> bool:
	var p := ship.global_position
	return a.area.global_position.distance_squared_to(p) < b.area.global_position.distance_squared_to(p)


func _launch_waiting() -> void:
	# One a pass: a ship just launched only shows in its bay after a physics
	# step (mark_used covers the Hyperion's bays; B5's arms keep their own state).
	_prune(_launch_queue)
	if _launch_queue.is_empty():
		return
	var c: Character = _launch_queue[0].get_ref()
	var galaxy := _carrier.galaxy
	var why := _still_waiting(c)
	if why == "":
		why = ShipLaunch.launch(_carrier, c, galaxy.ids) if galaxy else "no world"
	if why == ShipLaunch.NO_FREE_BAY:
		return
	_launch_queue.pop_front()
	if why:
		Log.log([c.name, " stops waiting to launch from ", _carrier.name, ": ", why], Log.MessageType.INFO)


## Why [param c] may no longer launch from the queue ("" when it may): still
## aboard, connected, and in the ready room if the carrier has one.
func _still_waiting(c: Character) -> String:
	if not c in _carrier.get_crew():
		return "not aboard"
	if c.is_player() and not c.player_connected:
		return "disconnected"
	var room := _carrier.ready_room()
	if room and c.current_console != room:
		return "left the ready room"
	return ""


func _free(lane: Lane) -> bool:
	return lane.cleared_ship() == null and not lane.busy and not _occupied(lane.area) and _now >= lane.cool_until


## Whether a body other than the carrier is inside [param area].
func _occupied(area: Area3D) -> bool:
	if not area.is_inside_tree():
		return false
	for body in area.get_overlapping_bodies():
		if not _own(body):
			return true
	return false


## Whether [param body] is the carrier or part of it (B5's rotating section).
func _own(body: Node) -> bool:
	return body == _carrier or _carrier.is_ancestor_of(body)


func _lane_of(ship: Ship) -> Lane:
	for lane in _all():
		if lane.cleared_ship() == ship:
			return lane
	return null


func _all() -> Array[Lane]:
	if not _found:
		_found = true
		for area in DockingPolicy.bays_of(_carrier):
			var lane := Lane.new()
			lane.area = area
			_lanes.append(lane)
	return _lanes


## Drops entries whose ship or character is gone.
static func _prune(queue: Array[WeakRef]) -> void:
	for i in range(queue.size() - 1, -1, -1):
		var n: Node = queue[i].get_ref()
		if n == null or not n.is_inside_tree() or n.is_queued_for_deletion():
			queue.remove_at(i)
