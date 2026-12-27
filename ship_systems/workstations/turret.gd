class_name TurretCapability
extends ConsoleCapability
## A console's turret (owner, 2026-11-29: one console per turret; a turret
## fires only with a gunner). system: the Turret. It also makes its sibling
## WeaponsCapability fire the turret's guns.
##
## Each tick (Ship._rollback_tick, after the characters' input):
## - an NPC gunner (server) keeps a target, the nearest hostile its side sees
##   within RANGE that the turret can reach, turns toward where its bolts will
##   meet it, and wants to fire (npc_wants_fire) when on target with a clear
##   line; its trigger goes through its input record like a pilot's.
## - a player gunner turns it with their rotation controls (input_turn, set by
##   Character._apply_input) and fires with the trigger. Their own client turns
##   it too, from the same input, corrected by the server's angles (Gunner
##   prediction, below). Other clients see it turn through the ship's snapshots.

## How far a gunner engages (metres) and how close a bolt must pass the target
## to fire (metres at the target's range). Placeholders for the owner's tuning.
const RANGE := 4000.0
const FIRE_MISS := 20.0
## An NPC gunner looks for a target this often (ticks), with one or without; at
## once when it sits down or loses the one it had. Each look goes through every
## ship its side sees, so gunners also look on ticks of their own (_look_wait).
const THINK_TICKS := 60

## A player gunner's rates this tick: x traverse, y elevation, -1..1.
var input_turn := Vector2.ZERO

var _target: WeakRef = null
## The tick an NPC gunner looks for a target next; -1: at once.
var _next_look := -1
var _npc_fire := false


## The turret it drives, or null.
func turret() -> Turret:
	return system as Turret


## The turret's own camera (Turret.camera, set in the turret's scene), the view
## of a player gunning it; null when the turret has none.
func view_camera() -> Camera3D:
	var t := turret()
	return t.camera if t and "camera" in t else null


## Who sits at its console (the first), or null. From the replicated seats, so
## a gunner's own client knows it is gunning (Console.occupants is server-only:
## through it, the client never predicted its turret).
func gunner() -> Character:
	var console := get_parent() as Console
	if console == null:
		return null
	var seated := console.seated()
	return seated[0] if not seated.is_empty() else null


## Whether the NPC gunner wants to fire this tick.
func npc_wants_fire() -> bool:
	return _npc_fire


## The target the NPC gunner is engaging, or null.
func target() -> Ship:
	var t: Ship = _target.get_ref() if _target else null
	return t if t and t.is_inside_tree() and not t.is_queued_for_deletion() else null


## Each tick, from its ship: the gunner turns it (see the class description).
func _rollback_tick(dt: float, tick: int, _is_fresh: bool) -> void:
	_npc_fire = false
	var t := turret()
	var c := gunner()
	if t == null:
		return
	if c == null:  # Nobody gunning (left, killed): snapshots draw it again.
		t.predicted_here = false
		_inputs.clear()
		_next_look = -1
		return
	_bind_weapons()
	var serving := not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	t.predicted_here = c.is_player() and not serving and c._plays_here()
	if c.is_player():
		if serving or c._plays_here():
			t.turn(input_turn, dt)
		if t.predicted_here:
			_record(tick, input_turn)  # Replayed after the server's state (receive_state).
		return
	if not serving:
		return  # NPC gunners think on the server only.
	var lost := _target != null and target() == null
	if lost or tick >= _next_look or tick < _next_look - THINK_TICKS:  # The last: the clock went back.
		_next_look = tick + _look_wait()
		var chosen := pick_target(c, t)
		_target = weakref(chosen) if chosen else null
	var enemy := target()
	if enemy == null:
		return
	var ship := t.get_parent()
	while ship and not ship is Ship:
		ship = ship.get_parent()
	var own_velocity: Vector3 = (ship as Ship).linear_velocity if ship else Vector3.ZERO
	var speed := t.guns()[0].speed if not t.guns().is_empty() else 0.0
	var muzzle := t.gun_axis_origin()
	# Where it will be when the trigger is read: a long step on, in a system without a player.
	var later := ((ship as Ship).step_ticks - 1) * NetworkTime.ticktime if ship else 0.0
	var lead := GunAim.lead_point(muzzle, own_velocity,
			enemy.global_position + (enemy.linear_velocity - own_velocity) * later,
			enemy.linear_velocity, speed)
	t.aim_at(lead, dt)
	var to_lead := lead - t.gun_axis_origin()
	var axis := t.gun_axis()
	if to_lead.length() > RANGE or axis.dot(to_lead) <= 0.0 or not t.can_reach(lead):
		return
	var miss := to_lead.length() * sin(axis.angle_to(to_lead))
	_npc_fire = miss <= FIRE_MISS and GunAim.line_clear(ship as Ship, enemy, axis, to_lead.length(),
			t.gun_axis_origin())


## Ticks from this look to the next: THINK_TICKS, but the first wait is shorter,
## by a different amount for each turret. A loaded world seats every gunner on
## the same tick, and they would all look together from then on.
func _look_wait() -> int:
	return THINK_TICKS if _next_look >= 0 else 1 + get_instance_id() % THINK_TICKS


## The ship [param c] (at [param t]) should fire on: the nearest ship hostile
## to them (Hostility.hostile_to: to their faction, or in an arena another wing
## of their air group) in their fog-of-war picture, within RANGE of the turret (and
## its doctrine's intercept_range, if any) and inside the turret's reach.
static func pick_target(c: Character, t: Turret) -> Ship:
	var galaxy := Galaxy.find_for(t)
	var system := System.find_for(t)
	if galaxy == null or system == null or c.faction == null:
		return null
	var reach := RANGE
	var doctrine := c.faction.get_doctrine()
	if doctrine:
		reach = minf(reach, doctrine.intercept_range)
	var best: Ship = null
	var best_d := INF
	for s in Engagement.seen_by_side(c, galaxy):
		if not Hostility.hostile_to(c, s, system.arena) or System.find_for(s) != system:
			continue
		var d := t.global_position.distance_to(s.global_position)
		if d <= reach and d < best_d and t.can_reach(s.global_position):
			best = s
			best_d = d
	return best


# Gunner prediction ------------------------------------------------------------
# A player's turret turns at once on their own client (_rollback_tick), and the
# server's angles correct it: after each tick loop the server sends the gunner
# its turret's angles and the last of their inputs it applied (send_state); the
# client takes those angles and replays its inputs since (receive_state). Turret
# motion is a pure function of the angles and the input, so the replay lands
# where the server will. As for a pilot's ship (ShipReconciler), simpler state.

## How many ticks of input the gunner's client keeps for replays (2 s).
const MAX_HISTORY := 120

var _inputs := {}  # Gunner's client: tick -> input_turn applied that tick.
## A correction: the server's state, replayed, landed this far (radians) from
## what this client had predicted. Logged every REPORT_USEC.
const CORRECTION := 0.001
const REPORT_USEC := 5_000_000
var _corrections := 0
var _states := 0
var _largest := 0.0
var _next_report_usec := 0


func _record(tick: int, turn_rates: Vector2) -> void:
	_inputs[tick] = turn_rates
	_inputs.erase(tick - MAX_HISTORY)  # One tick a tick: the history stays MAX_HISTORY long.


## Server, after each tick loop (Ship._after_tick_loop): a player gunning it
## from another machine gets its angles and the last of their inputs applied,
## with how many are queued and the cushion (their client's input lead).
## True when sent.
func send_state() -> bool:
	var t := turret()
	var c := gunner()
	if t == null or c == null or not c.is_player() or c._plays_here():
		return false
	if c.input_channel.last_applied_tick < 0 or not c.multiplayer_id in multiplayer.get_peers():
		return false
	_receive_state.rpc_id(c.multiplayer_id, c.input_channel.last_applied_tick, t.traverse, t.elevation,
			c.input_channel.queued(), c.input_channel.cushion)
	return true


## The gunner's client: the server's angles after input [param ack]. Unreliable
## but ordered: a lost one is made up by the next.
@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_state(ack: int, traverse: float, elevation: float, queued: int, cushion: int) -> void:
	receive_state(ack, traverse, elevation, queued, cushion)


## Takes the server's angles after input [param ack] and replays this client's
## inputs since, so its turret stays ahead of the server by exactly those.
func receive_state(ack: int, traverse: float, elevation: float, queued := -1, cushion := 0) -> void:
	var t := turret()
	if t == null:
		return
	var console := get_parent() as Console
	var ship := console.ship() if console else null
	if queued >= 0 and ship and ship.reconciler:
		ship.reconciler._steer_lead(queued, cushion)  # A gunner's input lead, as a pilot's.
	var predicted := Vector2(t.traverse, t.elevation)
	t.traverse = traverse
	t.elevation = elevation
	var keys := _inputs.keys()
	keys.sort()
	for k in keys:
		if k <= ack:
			_inputs.erase(k)
		else:
			t.turn(_inputs[k], NetworkTime.ticktime)
	t.show_angles()
	_note_correction(maxf(absf(wrapf(t.traverse - predicted.x, -PI, PI)), absf(t.elevation - predicted.y)))


## Counts how far a server state moved the prediction; logs every REPORT_USEC
## ("Turret prediction for X: N corrections"), as pilots' prediction does.
func _note_correction(size: float) -> void:
	_states += 1
	if size > CORRECTION:
		_corrections += 1
		_largest = maxf(_largest, size)
	var now := Time.get_ticks_usec()
	if _next_report_usec == 0:
		_next_report_usec = now + REPORT_USEC
	elif now >= _next_report_usec:
		_next_report_usec = now + REPORT_USEC
		Log.log(["Turret prediction for ", get_parent().name, ": ", _corrections, " corrections of ", _states,
				" states, largest ", snappedf(rad_to_deg(_largest), 0.001), " deg"], Log.MessageType.INFO)
		_corrections = 0
		_states = 0
		_largest = 0.0


## Points the sibling WeaponsCapability at the turret, so the trigger fires its guns.
func _bind_weapons() -> void:
	var console := get_parent() as Console
	var weapons := console.get_capability(WeaponsCapability) if console else null
	if weapons and system and weapons.system != system:
		weapons.system = system
