class_name JumpGateControl
extends SpaceObjectComponent
## A jump gate's automation (owner, 2026-12-04): gates are never crewed. A
## pilot asks by comms (target the gate, C, Request jump); the server checks the
## request and the gate opens itself. Once its vortex is fully open and nobody
## is in it for [member idle_close_seconds], it closes itself; after one has been
## through, already once no other could still make it ([member used_close_seconds]).
##
## A refusal is logged on the server and told to the players aboard the asking
## ship (Ship.comms._receive_comms_reply, shown by CommsReplyLabel).
##
## From hyperspace (placeholder routes, owner 2026-12-12): its system's point
## there has a nav beacon, whose BeaconRoute hands it ships arriving within
## 10 km (arrival): the gate opens for one (auto-open, no request), a blue exit
## here and a yellow entry at the beacon, its mouth facing the ship (a wide,
## level oval, as an upright gate's), and stays
## open while a ship it opened for is still arriving. Ships that arrive while
## it can't open (busy, or recharging) are told why by comms, as a refused
## request is (tell_waiting), and again every WAIT_NOTICE_SECONDS while they wait.

## How close a ship must be to ask, metres.
@export var request_range := 50000.0
## How long the open vortex waits empty before the gate closes it, seconds.
@export var idle_close_seconds := 30.0
## The same once a ship has been in it, when nobody else is coming (is_anyone_coming), seconds.
@export var used_close_seconds := 10.0

## How often a ship waiting at the beacon is told again, seconds: no more than
## the HUD line lasts (CommsReplyLabel.SHOW_USEC), so it stays up while it waits.
const WAIT_NOTICE_SECONDS := 5.0
## How hard a ship on its way in may speed up, m/s²: as hard as any (a Starfury: 37.5), so none
## that could have made it finds the gate closed.
const COMING_PUSH := 40.0

var _busy_tick := -1  # The last tick a ship was in its vortex.
## Ships waiting at the beacon, told why: instance ID -> [reason, tick told].
var _told := {}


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
		ship.comms.tell("%s refuses a jump: %s" % [object.name, why])
		return
	var drive := _drive()
	if drive.open(tick):
		Log.log([object.name, " opens for ", ship.name], Log.MessageType.INFO)


## Why the gate won't open for [param ship] at [param tick], or "" if it will.
## Its side doesn't matter: gates serve every ship (owner, 2026-12-13).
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
	var left := drive.recharge_left(tick)
	if left > 0:
		return "recharging, ready in %d s" % ceili(left * NetworkTime.ticktime)
	return ""


## Server, each tick: closes the open vortex once it has been empty long enough.
func server_tick(tick: int) -> void:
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
	var waited := tick - maxi(open_at, _busy_tick)
	if waited >= _ticks(idle_close_seconds) or (_busy_tick > open_at and waited >= _ticks(used_close_seconds) \
			and _entry() != null and not is_anyone_coming(tick)):
		if drive.close(tick):
			Log.log([object.name, " closes: unused"], Log.MessageType.INFO)


## How long from [param tick] until it closes its open vortex if nobody goes in, s;
## INF when it isn't fully open, or opened for a ship in hyperspace: it stays open
## while one is arriving (arrival). For a ship going in: once used, and nobody coming, it closes
## sooner (used_close_seconds).
func closes_in(tick: int) -> float:
	var drive := _drive()
	var point := drive.jump_point() if drive else null
	var timeline := point.get_component(VortexTimeline) as VortexTimeline if point else null
	if timeline == null or drive.is_inbound() or drive.target != TimedEffect.Target.OPEN \
			or not timeline.is_open(tick):
		return INF
	var idle_from := maxi(timeline.since_tick + timeline.ticks_for(&"open"), _busy_tick)
	return idle_close_seconds - (tick - idle_from) * NetworkTime.ticktime


## Whether a ship could still go in before the wait for one is over: an NPC's that means to,
## or any a player flies, near enough. Whoever could make it when the gate always waited
## [member idle_close_seconds] still can (#93).
func is_anyone_coming(tick: int) -> bool:
	var mouth := _entry()
	var zone := System.find_for(mouth) if mouth else null
	var hazard := mouth.get_component(VortexHazard) as VortexHazard if mouth else null
	if zone == null or hazard == null:
		return false
	var left := idle_close_seconds - (tick - _busy_tick) * NetworkTime.ticktime
	var moving := OrbitRails.velocity_of(mouth, tick)
	for ship in zone.get_ships():
		if ship.is_queued_for_deletion() or not ship.get_crew().any(func(c: Character) -> bool:
				return DockingPolicy.piloted_by(c) == ship and (c.is_player() or c.ai_pilot.is_bound_for(mouth, object))):
			continue
		var away := ship.global_position.distance_to(mouth.global_position) - maxf(hazard.mouth_width, hazard.mouth_height)
		if away <= (ship.motion_velocity() - moving).length() * left + 0.5 * COMING_PUSH * left * left:
			return true
	return false


## The mouth ships go in by: this gate's vortex, or, opened for one in hyperspace, the entry
## there. Null when it only lets ships out.
func _entry() -> SpaceObject:
	var drive := _drive()
	if drive == null:
		return null
	var point := drive.exit_point() if drive.is_inbound() else drive.jump_point()
	var vortex := point.get_component(JumpVortex) as JumpVortex if point else null
	return point if vortex and vortex.is_entry() else null


func _ticks(seconds: float) -> int:
	return roundi(seconds / NetworkTime.ticktime)


func _drive() -> JumpDrive:
	return object.get_component(JumpDrive) as JumpDrive if object else null


## Server, each tick from its beacon (BeaconRoute): [param ship] is arriving at
## [param point] in hyperspace (null: none is). Opens for it, or keeps an
## opening made for one from closing while it is on its way.
func arrival(ship: Ship, point: Vector3, tick: int) -> void:
	var drive := _drive()
	if ship == null or drive == null:
		return
	if drive.target == TimedEffect.Target.OPEN:
		if drive.is_inbound():
			_busy_tick = tick  # On its way to the entry opened for it.
		return  # Open for something else: it opens for this one once closed and recharged.
	var facing := point - ship.global_position
	if facing.length_squared() < 1.0:
		facing = -ship.global_basis.z  # On the point itself: the way it faces.
	if drive.open_from_hyperspace(tick, Transform3D(JumpDrive.upright_mouth(facing), point)):
		Log.log([object.name, " opens for ", ship.name, ", in hyperspace"], Log.MessageType.INFO)


## Server, each tick from its beacon (BeaconRoute), after [method arrival]:
## tells each of [param ships] (all those arriving) why the gate isn't opening,
## when it starts waiting, when the reason changes, and every
## WAIT_NOTICE_SECONDS while it waits; nothing to a ship it is open for.
## Through Ship.tell_players, so only the players aboard hear (fog of war: no
## other client learns of it), by an RPC only the server may send.
func tell_waiting(ships: Array[Ship], tick: int) -> void:
	var told := {}
	var reason := _wait_reason(tick)
	if reason != &"":
		var every := roundi(WAIT_NOTICE_SECONDS / NetworkTime.ticktime)
		for ship in ships:
			var id := ship.get_instance_id()
			var last: Array = _told.get(id, [&"", -1])
			if last[0] == reason and tick - last[1] < every:
				told[id] = last
				continue
			told[id] = [reason, tick]
			ship.comms.tell(_wait_text(reason, tick))
	_told = told  # Ships gone, or no longer waiting, are told afresh next time.


## Minutes and seconds for [param seconds], rounded up to 5 s: told every
## WAIT_NOTICE_SECONDS, the clock shown is never less than the wait left.
static func wait_clock(seconds: int) -> String:
	var s := ceili(seconds / 5.0) * 5
	return "%d:%02d" % [s / 60, s % 60]


## Why the gate can't open for a ship at its beacon at [param tick]: &"busy"
## (open, or still closing, for something else), &"recharging", or &"" (it can,
## or is open for one arriving: any ship may use that entry).
func _wait_reason(tick: int) -> StringName:
	var drive := _drive()
	if drive == null:
		return &""
	if drive.target == TimedEffect.Target.OPEN:
		return &"" if drive.is_inbound() else &"busy"
	if drive.recharge_left(tick) > 0:
		return &"recharging"
	if drive.jump_point() or drive.exit_point():
		return &"busy"  # Its last vortex still collapsing.
	return &""


func _wait_text(reason: StringName, tick: int) -> String:
	var zone := System.find_for(object)
	var gate_name := "%s gate" % zone.display_name if zone and zone.display_name != "" else String(object.name)
	if reason == &"recharging":
		var left := ceili(_drive().recharge_left(tick) * NetworkTime.ticktime)
		return "%s can't open yet: recharging, ready in %s" % [gate_name, wait_clock(left)]
	return "%s can't open yet: busy with another ship" % gate_name
