class_name BeaconRoute
extends SpaceObjectComponent
## A nav beacon's watch for ships arriving (owner, 2026-12-12: the route trigger
## moved from the gate onto its beacon). Server, each tick: a ship in its zone
## that comes within [member arrival_range] of the beacon, having been further
## out since it came into hyperspace, is arriving, whatever its side (owner,
## 2026-12-13: hostile ships may use any exit). The nearest one is handed to the
## beacon's gate (JumpGateControl.arrival), which opens for it at the beacon
## (auto-open) and stays open while it is still within range. Every ship
## arriving is told if the gate can't open yet (JumpGateControl.tell_waiting),
## and keeps arriving while it waits, so the gate opens for it once it can.
##
## A ship already within range that was never further out (it came out of this
## gate's exit, which is near the beacon) doesn't make the gate open; one that
## wants to go there anyway asks (ask_for_exit: an NPC travelling there, NPC
## travel slice 3, owner 2026-12-14) and is then arriving like the others.
##
## A player on a course to another beacon only passes by (NavCharts.passes_by, #109): the gate stays
## shut for them, and opens if they change their course to this one. Later: ships with no course
## have to ask, or take the first gate they reach (issue 109's table).

## Every nav beacon's, on every machine (System.calm_at).
const GROUP := &"nav_beacon_routes"

## How close to the beacon a ship comes to have the gate open, metres (owner,
## 2026-12-05: 15 km).
@export var arrival_range := 15000.0

## Server: the system this beacon marks (NavBeacons.place_all); its gate opens.
var system: System

var _gate: SpaceObject
## Ships seen beyond arrival_range: instance ID -> true.
var _away := {}


func _ready() -> void:
	add_to_group(GROUP)
	if multiplayer.is_server():
		NetworkTime.on_tick.connect(_on_tick)


func _on_tick(_delta: float, tick: int) -> void:
	server_tick(tick)


## Server: the jump gate in the system this beacon marks, or null.
func gate() -> SpaceObject:
	if is_instance_valid(_gate) and not _gate.is_queued_for_deletion():
		return _gate
	_gate = null
	if system and is_instance_valid(system):
		for o in system.get_objects():
			if o.get_component(JumpGateControl) and not o.is_queued_for_deletion():
				_gate = o
				break
	return _gate


## Server: [param ship] wants this beacon's exit. From the next tick it is
## arriving (the gate opens for it, or once it can), until it goes in or leaves
## arrival_range, even if it was never further out. Never from a client: an NPC's
## pilot, on the server.
func ask_for_exit(ship: Ship) -> void:
	if ship and multiplayer.is_server():
		_away[ship.get_instance_id()] = true


## Server, each tick: hands the gate the nearest ship arriving, or null.
func server_tick(tick: int) -> void:
	var g := gate()
	var zone := System.find_for(object)
	if g == null or zone == null or object.is_queued_for_deletion():
		_away.clear()
		return
	var control := g.get_component(JumpGateControl) as JumpGateControl
	var point := object.global_position
	var galaxy := Galaxy.find_for(object)
	var charts := galaxy.charts if galaxy else null
	var away := {}
	var arriving: Ship = null
	var arrivals: Array[Ship] = []
	for ship in zone.get_ships():
		if ship.is_queued_for_deletion():
			continue
		var id := ship.get_instance_id()
		if ship.global_position.distance_to(point) > arrival_range:
			away[id] = true
		elif _away.has(id):
			away[id] = true  # Still arriving until it goes in or turns away.
			if charts and charts.passes_by(ship, object.ship_id):
				continue
			arrivals.append(ship)
			if arriving == null or ship.global_position.distance_to(point) \
					< arriving.global_position.distance_to(point):
				arriving = ship
	_away = away
	control.arrival(arriving, point, tick)
	control.tell_waiting(arrivals, tick)
