class_name JumpGateControl
extends SpaceObjectComponent
## A jump gate's automation (owner, 2026-12-04): gates are never crewed. A
## pilot asks by comms (target the gate, C, Request jump); the server checks the
## request and the gate opens itself. Once its vortex is fully open and nobody
## is in it for [member idle_close_seconds], it closes itself.
##
## A refusal is logged on the server and told to the players aboard the asking
## ship (Ship._receive_comms_reply, shown by CommsReplyLabel).
##
## From hyperspace (placeholder routes, owner 2026-12-12): when its system has
## a point there (System.hyperspace_point), a ship in hyperspace that comes
## within [member arrival_range] of it, having been further out since it came
## into hyperspace, makes the gate open for it (auto-open, no request): a blue
## exit here and a yellow entry at the point, its mouth facing the ship. The
## gate stays open while a ship it opened for is still within range.

## How close a ship must be to ask, metres.
@export var request_range := 50000.0
## How long the open vortex waits empty before the gate closes it, seconds.
@export var idle_close_seconds := 30.0
## How close to the gate's point in hyperspace a ship comes to have it open,
## metres (owner, 2026-12-05: 15 km).
@export var arrival_range := 15000.0

var _busy_tick := -1  # The last tick a ship was in its vortex.
## Ships in hyperspace seen beyond arrival_range of our point: instance ID -> true.
var _away := {}


func _ready() -> void:
	if multiplayer.is_server():
		NetworkTime.on_tick.connect(_on_tick)


func _on_tick(_delta: float, tick: int) -> void:
	server_tick(tick)


## A pilot asks the gate to open (comms). The asker is the sender's character,
## who must be flying a ship (its helm).
@rpc("any_peer", "call_local", "reliable")
func request_jump() -> void:
	if not multiplayer.is_server():
		return
	var ship := DockingPolicy.piloted_by(sender_character())
	if ship:
		request_from(ship, NetworkTime.tick)


## Server: [param ship] asks the gate to open at [param tick].
func request_from(ship: Ship, tick: int) -> void:
	var why := refusal_for(ship, tick)
	if why:
		Log.log([ship.name, " asks ", object.name, " for a jump: ", why], Log.MessageType.INFO)
		ship.tell_players(&"_receive_comms_reply", "%s refuses a jump: %s" % [object.name, why])
		return
	var drive := _drive()
	if drive.open(tick):
		Log.log([object.name, " opens for ", ship.name], Log.MessageType.INFO)


## Why the gate won't open for [param ship] at [param tick], or "" if it will.
func refusal_for(ship: Ship, tick: int = NetworkTime.tick) -> String:
	var drive := _drive()
	if drive == null:
		return "no jump drive"
	if ship == null or System.find_for(ship) != System.find_for(object):
		return "not in its system"
	var galaxy := Galaxy.find_for(object)
	if galaxy and galaxy.zones.hyperspace() == null:
		return "no hyperspace to jump to"  # The ship would be lost (JumpEntrance).
	if ship.global_position.distance_to(object.global_position) > request_range:
		return "too far away (ask within %d km)" % roundi(request_range / 1000.0)
	var system := System.find_for(object)
	if Hostility.hostile(object.faction, ship.faction, system != null and system.arena):
		return "hostile"
	var left := drive.recharge_left(tick)
	if left > 0:
		return "recharging, ready in %d s" % ceili(left * NetworkTime.ticktime)
	return ""


## Server, each tick: closes the open vortex once it has been empty long enough.
func server_tick(tick: int) -> void:
	_route(tick)
	var drive := _drive()
	var point := drive.jump_point() if drive else null
	if point == null or drive.target != TimedEffect.Target.OPEN:
		_busy_tick = -1
		return
	var timeline: VortexTimeline = point.get_component(VortexTimeline)
	var hazard: VortexHazard = point.get_component(VortexHazard)
	if timeline == null or not timeline.is_open(tick):
		return
	var open_at := timeline.since_tick + timeline.ticks_for(&"open")
	if hazard and not hazard.occupants().is_empty():
		_busy_tick = tick
	if tick - maxi(open_at, _busy_tick) >= roundi(idle_close_seconds / NetworkTime.ticktime):
		if drive.close(tick):
			Log.log([object.name, " closes: unused"], Log.MessageType.INFO)


func _drive() -> JumpDrive:
	return object.get_component(JumpDrive) as JumpDrive if object else null


## Server: opens for a ship flying up to our point in hyperspace, and keeps an
## open vortex from closing while one is near it.
func _route(tick: int) -> void:
	var system := System.find_for(object)
	var galaxy := Galaxy.find_for(object)
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	var drive := _drive()
	if drive == null or system == null or hyperspace == null or hyperspace == system \
			or not system.has_hyperspace_point():
		_away.clear()
		return
	var point := system.hyperspace_point
	var away := {}
	var arriving: Ship = null
	for ship in hyperspace.get_ships():
		if ship.is_queued_for_deletion():
			continue
		var id := ship.get_instance_id()
		if ship.global_position.distance_to(point) > arrival_range:
			away[id] = true
		elif _away.has(id) and not Hostility.hostile(object.faction, ship.faction, system.arena):
			away[id] = true  # Still ours until it goes in or turns away.
			if arriving == null or ship.global_position.distance_to(point) \
					< arriving.global_position.distance_to(point):
				arriving = ship
	_away = away
	if arriving == null:
		return
	if drive.target == TimedEffect.Target.OPEN:
		if drive.is_inbound():
			_busy_tick = tick  # On its way to the entry opened for it.
		return  # Open for something else: it opens for this one once closed and recharged.
	var facing := point - arriving.global_position
	if facing.length_squared() < 1.0:
		facing = -arriving.global_basis.z  # On the point itself: the way it faces.
	var up := Vector3.UP if absf(facing.normalized().dot(Vector3.UP)) < 0.99 else Vector3.BACK
	if drive.open_from_hyperspace(tick, Transform3D(Basis.looking_at(facing, up), point)):
		Log.log([object.name, " opens for ", arriving.name, ", in hyperspace"], Log.MessageType.INFO)
